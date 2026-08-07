"""
encryption.py — Module 2 (Encryption Module)

Implements the hybrid AES-256 + ECC pipeline described in Algorithm 2
(Steps 3-5) of the SafeDox report:

  1. Generate a fresh, random AES-256 session key.
  2. Encrypt the plaintext document with that key using Fernet
     (AES-256-CBC + HMAC-SHA256, both NIST-approved primitives).
  3. Wrap (encrypt) the AES session key itself with the receiver's ECC
     public key using ECIES, so only the receiver's private key can
     recover it.

This module never persists plaintext or the raw AES key to disk.
"""

import base64
import secrets

from cryptography.fernet import Fernet, InvalidToken
from ecies import encrypt as ecies_encrypt, decrypt as ecies_decrypt


def generate_session_key() -> bytes:
    """32 random bytes, base64-urlsafe-encoded so it's a valid Fernet key."""
    return base64.urlsafe_b64encode(secrets.token_bytes(32))


def encrypt_document(plaintext_bytes: bytes, receiver_public_key_hex: str):
    """
    Equation (i) and (ii) from Algorithm 2.

    Returns:
        ciphertext (bytes): Fernet(AES-256-CBC + HMAC) output
        wrapped_key (bytes): ECIES-wrapped AES session key
    """
    session_key = generate_session_key()

    fernet = Fernet(session_key)
    ciphertext = fernet.encrypt(plaintext_bytes)

    # ECIES expects the raw AES key bytes (not the base64 form) — either works,
    # we wrap the base64 form so the receiver gets back exactly what Fernet needs.
    wrapped_key = ecies_encrypt(receiver_public_key_hex, session_key)

    # Session key is discarded here — it never leaves this function's scope.
    return ciphertext, wrapped_key


def decrypt_document(ciphertext: bytes, wrapped_key: bytes, receiver_private_key_hex: str) -> bytes:
    """
    Server-side helper mirroring Algorithm 3 Steps 7-8. NOTE: in the real
    SafeDox flow this happens ON THE DEVICE (Module 6), never on the backend,
    because the private key must never leave the phone's secure keystore.
    This function is provided only for local testing/dev of the crypto pipeline.
    """
    session_key = ecies_decrypt(receiver_private_key_hex, wrapped_key)
    fernet = Fernet(session_key)
    try:
        return fernet.decrypt(ciphertext)
    except InvalidToken as exc:
        raise ValueError("Integrity check failed: ciphertext or HMAC tag invalid") from exc


def pack_payload(ciphertext: bytes, wrapped_key: bytes) -> bytes:
    """
    Combine ciphertext + wrapped key into the single binary object that gets
    uploaded to IPFS (see 'Off-Chain Encrypted Payload', Table 5.4).
    Format: 4-byte big-endian length of wrapped_key, then wrapped_key, then ciphertext.
    """
    key_len = len(wrapped_key).to_bytes(4, "big")
    return key_len + wrapped_key + ciphertext


def unpack_payload(payload: bytes):
    key_len = int.from_bytes(payload[:4], "big")
    wrapped_key = payload[4:4 + key_len]
    ciphertext = payload[4 + key_len:]
    return ciphertext, wrapped_key
