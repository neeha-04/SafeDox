"""
database.py — lightweight local metadata store.

The blockchain stores everything that needs to be tamper-proof and
auditable (CID, sender, receiver, view counts). It deliberately does NOT
store the wrapped AES key or user public keys — those aren't access-control
data, they're just convenience lookups, so keeping them on-chain would waste
gas for no security benefit. This sqlite DB holds that supporting data:

    users(address, public_key)         — so senders can look up a
                                          receiver's ECC public key
    wrapped_keys(doc_id, wrapped_key)  — the ECIES-wrapped AES key for each
                                          document, handed back to the
                                          receiver alongside the ciphertext

Nothing sensitive (private keys, plaintext, raw AES keys) is ever stored here.
"""

import sqlite3
from pathlib import Path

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
            address     TEXT PRIMARY KEY,
            public_key  TEXT NOT NULL,
            created_at  TEXT DEFAULT CURRENT_TIMESTAMP
        );

        CREATE TABLE IF NOT EXISTS wrapped_keys (
            doc_id        INTEGER PRIMARY KEY,
            wrapped_key   TEXT NOT NULL,
            filename      TEXT,
            created_at    TEXT DEFAULT CURRENT_TIMESTAMP
        );
        """
    )
    conn.commit()
    conn.close()


def register_user(address: str, public_key: str) -> None:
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
