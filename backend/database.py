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

import sqlite3
from pathlib import Path

from werkzeug.security import check_password_hash, generate_password_hash

DB_PATH = Path(__file__).parent / "safedox.db"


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
        """
    )
    # Lightweight migration for anyone upgrading an existing safedox.db that
    # predates the username/password_hash columns.
    existing_columns = {row["name"] for row in conn.execute("PRAGMA table_info(users)")}
    if "username" not in existing_columns:
        conn.execute("ALTER TABLE users ADD COLUMN username TEXT")
    if "password_hash" not in existing_columns:
        conn.execute("ALTER TABLE users ADD COLUMN password_hash TEXT")
    conn.commit()
    conn.close()


def register_user(address: str, public_key: str) -> None:
    """Registers/updates ONLY the address->public_key mapping (unchanged
    behavior — this is what the crypto layer calls automatically on every
    app launch, independent of whether the user has an account/password)."""
    conn = get_connection()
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


def create_account(username: str, password: str, address: str, public_key: str) -> None:
    """
    Creates a new username/password account bound to an existing on-chain
    address + public key (the address/public key should already have been
    generated client-side and passed in here — this function does NOT
    generate keys itself, since it never touches private key material).
    """
    username = username.strip()
    if not username or len(username) < 3:
        raise AuthError("Username must be at least 3 characters.")
    if not password or len(password) < 6:
        raise AuthError("Password must be at least 6 characters.")

    conn = get_connection()
    existing_username = conn.execute(
        "SELECT address FROM users WHERE username = ?", (username,)
    ).fetchone()
    if existing_username:
        conn.close()
        raise AuthError(f"Username '{username}' is already taken.")

    password_hash = generate_password_hash(password)
    conn.execute(
        "INSERT INTO users (address, public_key, username, password_hash) VALUES (?, ?, ?, ?) "
        "ON CONFLICT(address) DO UPDATE SET "
        "public_key = excluded.public_key, username = excluded.username, "
        "password_hash = excluded.password_hash",
        (address.lower(), public_key, username, password_hash),
    )
    conn.commit()
    conn.close()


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
        "SELECT address, public_key, password_hash FROM users WHERE username = ?",
        (username.strip(),),
    ).fetchone()
    conn.close()

    if not row or not row["password_hash"] or not check_password_hash(row["password_hash"], password):
        raise AuthError("Incorrect username or password.")

    return {"address": row["address"], "public_key": row["public_key"]}


def save_wrapped_key(doc_id: int, wrapped_key_b64: str, filename: str = "") -> None:
    conn = get_connection()
    conn.execute(
        "INSERT OR REPLACE INTO wrapped_keys (doc_id, wrapped_key, filename) VALUES (?, ?, ?)",
        (doc_id, wrapped_key_b64, filename),
    )
    conn.commit()
    conn.close()


def get_wrapped_key(doc_id: int) -> dict | None:
    conn = get_connection()
    row = conn.execute(
        "SELECT wrapped_key, filename FROM wrapped_keys WHERE doc_id = ?", (doc_id,)
    ).fetchone()
    conn.close()
    if not row:
        return None
    return {"wrapped_key": row["wrapped_key"], "filename": row["filename"]}
