"""
database.py — lightweight local metadata store.

The blockchain stores everything that needs to be tamper-proof and
auditable (CID, sender, receiver, view counts). It deliberately does NOT
store the wrapped AES key or user public keys — those aren't access-control
data, they're just convenience lookups, so keeping them on-chain would waste
gas for no security benefit. This sqlite DB holds that supporting data:

    users(address, public_key, username, password_hash)
                                        — public key lookups (as before),
                                          PLUS a human-friendly account
                                          layer: username + hashed password,
                                          so people log in with a name they
                                          chose instead of a raw 0x address.
    wrapped_keys(doc_id, wrapped_key)  — the ECIES-wrapped AES key for each
                                          document, handed back to the
                                          receiver alongside the ciphertext

Nothing sensitive (private keys, plaintext, raw AES keys) is ever stored here.

IMPORTANT — what login/register does and doesn't do:
Adding a username/password here does NOT change SafeDox's core security
model. The ECC private key still never leaves the user's device (browser
IndexedDB / phone secure storage). Login only verifies the human is who
they say they are and looks up which on-chain address/public key belongs
to that username — it is not a substitute for having the matching private
key, and it does not let the backend decrypt anything. A concrete
consequence: if someone registers on Device A, then logs in with the
correct password on a brand-new Device B (which has no local private key),
the login itself will succeed, but Device B cannot decrypt any documents
sent to the Device-A identity, because the private key was never on
Device B and this system does not transmit or recover it. See
backend/README.md's "Known limitations" section for how the web client
handles this case.
"""

import os
import re
import sqlite3
from pathlib import Path

from werkzeug.security import check_password_hash, generate_password_hash

# In dev this is just backend/safedox.db, same as before. In production,
# set DB_PATH to a file on a mounted persistent disk (see render.yaml) so
# the database survives restarts/redeploys instead of living on the
# container's ephemeral filesystem.
DB_PATH = Path(os.environ.get("DB_PATH", Path(__file__).parent / "safedox.db"))
DB_PATH.parent.mkdir(parents=True, exist_ok=True)


def get_connection() -> sqlite3.Connection:
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    return conn


def init_db() -> None:
    conn = get_connection()
    conn.executescript(
        """
        CREATE TABLE IF NOT EXISTS users (
            address        TEXT PRIMARY KEY,
            public_key     TEXT NOT NULL,
            username       TEXT UNIQUE,
            password_hash  TEXT,
            created_at     TEXT DEFAULT CURRENT_TIMESTAMP
        );

        CREATE TABLE IF NOT EXISTS wrapped_keys (
            doc_id        INTEGER PRIMARY KEY,
            wrapped_key   TEXT NOT NULL,
            filename      TEXT,
            created_at    TEXT DEFAULT CURRENT_TIMESTAMP
        );

        -- One row per successful open, with the on-chain transaction that spent the view.
        CREATE TABLE IF NOT EXISTS access_log (
            id               INTEGER PRIMARY KEY AUTOINCREMENT,
            doc_id           INTEGER NOT NULL,
            tx_hash          TEXT,
            views_remaining  INTEGER,
            accessed_at      INTEGER NOT NULL
        );
        """
    )
    # Lightweight migration for anyone upgrading an existing safedox.db that
    # predates the username/password_hash columns.
    existing_columns = {row["name"] for row in conn.execute("PRAGMA table_info(users)")}
    if "username" not in existing_columns:
        conn.execute("ALTER TABLE users ADD COLUMN username TEXT")
    if "password_hash" not in existing_columns:
        conn.execute("ALTER TABLE users ADD COLUMN password_hash TEXT")
    wk_columns = {row["name"] for row in conn.execute("PRAGMA table_info(wrapped_keys)")}
    if "allow_download" not in wk_columns:
        # 0 = view-only (the default, always). Only the sender can set 1.
        conn.execute("ALTER TABLE wrapped_keys ADD COLUMN allow_download INTEGER NOT NULL DEFAULT 0")
    if "key_backup" not in existing_columns:
        # Password-encrypted copy of the user's private key. The server can't read it.
        conn.execute("ALTER TABLE users ADD COLUMN key_backup TEXT")
    if "share_tx" not in wk_columns:
        conn.execute("ALTER TABLE wrapped_keys ADD COLUMN share_tx TEXT")  # tx hash of shareDocument
    if "wrap_pubkey" not in wk_columns:
        # The receiver public key the AES key was wrapped with. Lets the app tell, BEFORE a view is
        # used, that a document is locked to a key the receiver no longer has.
        conn.execute("ALTER TABLE wrapped_keys ADD COLUMN wrap_pubkey TEXT")
    if "erased" not in wk_columns:
        # 1 = the sender erased the file from IPFS (right to erasure). On-chain record is untouched.
        conn.execute("ALTER TABLE wrapped_keys ADD COLUMN erased INTEGER NOT NULL DEFAULT 0")
    for col, ddl in (("sender", "TEXT"), ("receiver", "TEXT"), ("expires_at", "INTEGER")):
        if col not in wk_columns:
            conn.execute(f"ALTER TABLE wrapped_keys ADD COLUMN {col} {ddl}")
    conn.commit()
    conn.close()


def register_user(address: str, public_key: str) -> None:
    """Registers/updates ONLY the address->public_key mapping (unchanged
    behavior — this is what the crypto layer calls automatically on every
    app launch, independent of whether the user has an account/password)."""
    conn = get_connection()
    row = conn.execute(
        "SELECT password_hash FROM users WHERE address = ?", (address.lower(),)
    ).fetchone()
    if row and row["password_hash"]:
        # An account owns this address; its key may only be changed through
        # the authenticated /api/auth/rekey route, never anonymously.
        conn.close()
        raise AuthError("This address belongs to an account. Log in to change its key.")
    conn.execute(
        "INSERT INTO users (address, public_key) VALUES (?, ?) "
        "ON CONFLICT(address) DO UPDATE SET public_key = excluded.public_key",
        (address.lower(), public_key),
    )
    conn.commit()
    conn.close()


def get_public_key(address: str) -> str | None:
    conn = get_connection()
    row = conn.execute("SELECT public_key FROM users WHERE address = ?", (address.lower(),)).fetchone()
    conn.close()
    return row["public_key"] if row else None


class AuthError(Exception):
    pass


USERNAME_RE = re.compile(r"^[A-Za-z0-9_.-]{3,30}$")


def create_account(username: str, password: str, address: str, public_key: str, key_backup: str | None = None) -> None:
    """
    Creates a new username/password account bound to an address + public
    key the client generated. The address is permanent: it is fixed here
    and never changes for the life of the account. Usernames are unique
    case-insensitively ("Alice" and "alice" are the same person).
    """
    username = (username or "").strip()
    if not USERNAME_RE.match(username):
        raise AuthError("Username must be 3-30 characters: letters, numbers, dot, dash or underscore.")
    if not password or len(password) < 8:
        raise AuthError("Password must be at least 8 characters.")

    conn = get_connection()
    if conn.execute("SELECT 1 FROM users WHERE lower(username) = lower(?)", (username,)).fetchone():
        conn.close()
        raise AuthError(f"Username '{username}' is already taken.")

    owner = conn.execute(
        "SELECT password_hash FROM users WHERE address = ?", (address.lower(),)
    ).fetchone()
    if owner and owner["password_hash"]:
        conn.close()
        raise AuthError("That address already belongs to another account.")

    conn.execute(
        "INSERT INTO users (address, public_key, username, password_hash, key_backup) VALUES (?, ?, ?, ?, ?) "
        "ON CONFLICT(address) DO UPDATE SET "
        "public_key = excluded.public_key, username = excluded.username, "
        "password_hash = excluded.password_hash, key_backup = excluded.key_backup",
        (address.lower(), public_key, username, generate_password_hash(password), key_backup),
    )
    conn.commit()
    conn.close()


def rekey_account(username: str, password: str, public_key: str) -> dict:
    """
    For logging in on a new device that has no private key: after the
    password is verified, swap in a new public key but KEEP the same
    permanent address. Documents encrypted to the old key can't be opened
    with the new one (the old private key is gone), but the user's
    identity - username and address - stays the same for everyone else.
    """
    account = verify_login(username, password)
    conn = get_connection()
    conn.execute(
        "UPDATE users SET public_key = ?, key_backup = NULL WHERE address = ?",
        (public_key, account["address"]),
    )
    conn.commit()
    conn.close()
    return {"address": account["address"], "public_key": public_key}


def change_password(username: str, old_password: str, new_password: str, key_backup: str | None = None) -> None:
    """Changes the password after verifying the old one. If the account has a
    password-encrypted key backup, the client must send a re-encrypted blob
    (key_backup); otherwise the stale backup is dropped so it can't be
    restored with a password that no longer exists."""
    account = verify_login(username, old_password)
    if not new_password or len(new_password) < 8:
        raise AuthError("New password must be at least 8 characters.")
    if new_password == old_password:
        raise AuthError("New password must be different from the current one.")
    conn = get_connection()
    conn.execute(
        "UPDATE users SET password_hash = ?, key_backup = ? WHERE address = ?",
        (generate_password_hash(new_password), key_backup, account["address"]),
    )
    conn.commit()
    conn.close()


def set_key_backup(username: str, password: str, key_backup: str) -> None:
    """Stores the password-encrypted key blob after re-verifying the password."""
    account = verify_login(username, password)
    conn = get_connection()
    conn.execute("UPDATE users SET key_backup = ? WHERE address = ?", (key_backup, account["address"]))
    conn.commit()
    conn.close()


def get_user_by_username(username: str) -> dict | None:
    """Looks up a user by username (case-insensitive) so senders can type
    a name instead of a 0x address."""
    conn = get_connection()
    row = conn.execute(
        "SELECT username, address, public_key, (key_backup IS NOT NULL) AS has_backup FROM users WHERE lower(username) = lower(?)",
        ((username or "").strip(),),
    ).fetchone()
    conn.close()
    if not row:
        return None
    d = dict(row)
    d["has_backup"] = bool(d["has_backup"])
    return d


def usernames_for_addresses(addresses: list[str]) -> dict:
    """{lowercase address: username} for every address that has an account."""
    addresses = list({a.lower() for a in addresses})
    if not addresses:
        return {}
    conn = get_connection()
    marks = ",".join("?" * len(addresses))
    rows = conn.execute(
        f"SELECT address, username FROM users WHERE address IN ({marks}) AND username IS NOT NULL",
        addresses,
    ).fetchall()
    conn.close()
    return {r["address"]: r["username"] for r in rows}


def verify_login(username: str, password: str) -> dict:
    """
    Checks username/password and returns the associated {address,
    public_key} on success. Raises AuthError on any failure — deliberately
    the same generic message whether the username doesn't exist or the
    password is wrong, so a login attempt can't be used to enumerate which
    usernames are registered.
    """
    conn = get_connection()
    row = conn.execute(
        "SELECT address, public_key, password_hash, username, key_backup FROM users WHERE lower(username) = lower(?)",
        (username.strip(),),
    ).fetchone()
    conn.close()

    if not row or not row["password_hash"] or not check_password_hash(row["password_hash"], password):
        raise AuthError("Incorrect username or password.")

    return {"address": row["address"], "public_key": row["public_key"], "username": row["username"], "key_backup": row["key_backup"]}


def save_wrapped_key(doc_id: int, wrapped_key_b64: str, filename: str = "", allow_download: bool = False,
                     sender: str = "", receiver: str = "", expires_at: int | None = None,
                     wrap_pubkey: str | None = None, share_tx: str | None = None) -> None:
    conn = get_connection()
    conn.execute(
        "INSERT OR REPLACE INTO wrapped_keys (doc_id, wrapped_key, filename, allow_download, sender, receiver, expires_at, wrap_pubkey, share_tx) "
        "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
        (doc_id, wrapped_key_b64, filename, 1 if allow_download else 0, sender.lower(), receiver.lower(), expires_at, wrap_pubkey, share_tx),
    )
    conn.commit()
    conn.close()


ACCESS_WINDOW_SECS = 5 * 86400  # every share stops working 5 days after it was shared


def effective_deadline(expires_at, created_at):
    """Earlier of the sender's chosen expiry and the 5-day access window (applies to old shares too)."""
    import calendar, time as _t
    try:
        hard = calendar.timegm(_t.strptime(created_at, "%Y-%m-%d %H:%M:%S")) + ACCESS_WINDOW_SECS
    except Exception:
        return expires_at
    if expires_at:  # sender chose an expiry (24h-7d): honour it, never beyond 7 days
        return min(expires_at, hard + 2 * 86400)
    return hard  # old shares with no expiry: 5-day window


def get_wrapped_key(doc_id: int) -> dict | None:
    conn = get_connection()
    row = conn.execute(
        "SELECT wrapped_key, filename, allow_download, expires_at, erased, created_at FROM wrapped_keys WHERE doc_id = ?", (doc_id,)
    ).fetchone()
    conn.close()
    if not row:
        return None
    return {
        "wrapped_key": row["wrapped_key"],
        "filename": row["filename"],
        "allow_download": bool(row["allow_download"]),
        "expires_at": effective_deadline(row["expires_at"], row["created_at"]),
        "erased": bool(row["erased"]),
    }


def get_doc_meta(doc_ids: list[int]) -> dict:
    """{doc_id: {filename, allow_download, expires_at}} - used to enrich lists."""
    if not doc_ids:
        return {}
    conn = get_connection()
    marks = ",".join("?" * len(doc_ids))
    rows = conn.execute(
        f"SELECT doc_id, filename, allow_download, expires_at, erased, wrap_pubkey, created_at FROM wrapped_keys WHERE doc_id IN ({marks})",
        list(doc_ids),
    ).fetchall()
    conn.close()
    return {
        r["doc_id"]: {"filename": r["filename"], "allow_download": bool(r["allow_download"]), "expires_at": effective_deadline(r["expires_at"], r["created_at"]), "erased": bool(r["erased"]), "wrap_pubkey": r["wrap_pubkey"]}
        for r in rows
    }


def mark_erased(doc_id: int) -> None:
    """Right to erasure: flag the document as erased and destroy the stored
    wrapped key too, so no key material for the erased file is retained."""
    conn = get_connection()
    conn.execute("UPDATE wrapped_keys SET erased = 1, wrapped_key = '' WHERE doc_id = ?", (doc_id,))
    conn.commit()
    conn.close()


def add_access(doc_id: int, tx_hash: str | None, views_remaining: int) -> None:
    conn = get_connection()
    conn.execute(
        "INSERT INTO access_log (doc_id, tx_hash, views_remaining, accessed_at) VALUES (?, ?, ?, ?)",
        (doc_id, tx_hash, views_remaining, int(__import__("time").time())),
    )
    conn.commit()
    conn.close()


def get_history(doc_id: int) -> dict:
    """Share transaction + every recorded open for a document (the audit trail)."""
    conn = get_connection()
    share = conn.execute("SELECT share_tx FROM wrapped_keys WHERE doc_id = ?", (doc_id,)).fetchone()
    rows = conn.execute(
        "SELECT tx_hash, views_remaining, accessed_at FROM access_log WHERE doc_id = ? ORDER BY id", (doc_id,)
    ).fetchall()
    conn.close()
    return {
        "doc_id": doc_id,
        "share_tx": share["share_tx"] if share else None,
        "accesses": [{"tx": r["tx_hash"], "views_remaining": r["views_remaining"], "time": r["accessed_at"]} for r in rows],
    }


def docs_missing_sender() -> list[int]:
    """Documents saved before sender tracking existed (no sender recorded)."""
    conn = get_connection()
    rows = conn.execute("SELECT doc_id FROM wrapped_keys WHERE sender IS NULL OR sender = ''").fetchall()
    conn.close()
    return [r["doc_id"] for r in rows]


def set_parties(doc_id: int, sender: str, receiver: str) -> None:
    conn = get_connection()
    conn.execute("UPDATE wrapped_keys SET sender = ?, receiver = ? WHERE doc_id = ?", (sender.lower(), receiver.lower(), doc_id))
    conn.commit()
    conn.close()


def get_sent_doc_ids(sender_address: str) -> list[int]:
    """doc_ids this address has sent (the contract can only look up by receiver)."""
    conn = get_connection()
    rows = conn.execute(
        "SELECT doc_id FROM wrapped_keys WHERE sender = ? ORDER BY doc_id DESC", (sender_address.lower(),)
    ).fetchall()
    conn.close()
    return [r["doc_id"] for r in rows]
