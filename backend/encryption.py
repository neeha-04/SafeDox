"""
encryption.py — SafeDox Phase 1: Encryption Layer

Implements the hybrid AES-256 + ECC scheme described in Section K of the
project documentation:

  1. Every user has an ECC keypair (secp256k1). Private key never leaves
     the owning device/user; public key is shared so others can encrypt
     documents for them.
  2. Every document gets a fresh random AES-256 session key (via Fernet,
     which is AES-256-CBC + HMAC-SHA256, giving both confidentiality and
     integrity).
  3. The AES session key is "wrapped" (encrypted) using the receiver's ECC
     public key via ECIES, so only the receiver's private key can recover it.
  4. The document itself is encrypted with the AES session key.

In production this logic is meant to run on the sender's phone (Flutter).
It is implemented here in Python so the backend can (a) expose it for
testing/demo purposes and (b) because eciespy is the most mature ECIES
implementation available and is used as the reference implementation the
Flutter/Dart side (pointycastle) must stay byte-compatible with.

None of these functions ever write plaintext to disk or to the network —
callers are responsible for keeping decrypted bytes in memory only.
"""

import base64
import os

from cryptography.fernet import Fernet, InvalidToken
from ecies import encrypt as ecies_encrypt, decrypt as ecies_decrypt
from ecies.utils import generate_eth_key


# ---------------------------------------------------------------------------
# ECC identity keys (one per user, generated once at registration)
# ---------------------------------------------------------------------------

def generate_ecc_keypair() -> tuple[str, str]:
    """
    Generates a secp256k1 ECC keypair for a new user.

    Returns:
        (private_key_hex, public_key_hex) — both as '0x...' hex strings.
        The private key must be stored ONLY on the user's device
        (flutter_secure_storage). The public key is safe to publish and is
        what senders use to encrypt documents for this user.
    """
    key = generate_eth_key()
    private_key_hex = key.to_hex()
    public_key_hex = key.public_key.to_hex()
    return private_key_hex, public_key_hex


# ---------------------------------------------------------------------------
# Per-document AES session key
# ---------------------------------------------------------------------------

def generate_aes_key() -> bytes:
    """Generates a fresh, random 256-bit Fernet (AES-256-CBC+HMAC) key."""
    return Fernet.generate_key()


# ---------------------------------------------------------------------------
# ECIES key wrapping — protects the AES key in transit
# ---------------------------------------------------------------------------

def wrap_aes_key(aes_key: bytes, receiver_public_key_hex: str) -> bytes:
    """
    Encrypts (wraps) an AES session key with the receiver's ECC public key.
    Only the matching private key can unwrap it. Raw AES key is never sent
    over the network on its own.
    """
    return ecies_encrypt(receiver_public_key_hex, aes_key)


def unwrap_aes_key(wrapped_key: bytes, receiver_private_key_hex: str) -> bytes:
    """Recovers the original AES session key using the receiver's ECC private key."""
    return ecies_decrypt(receiver_private_key_hex, wrapped_key)


# ---------------------------------------------------------------------------
# Document encryption — the actual file content
# ---------------------------------------------------------------------------

def encrypt_file(plaintext_bytes: bytes, aes_key: bytes) -> bytes:
    """Encrypts document bytes with AES-256 (Fernet). Output is pure ciphertext."""
    f = Fernet(aes_key)
    return f.encrypt(plaintext_bytes)


def decrypt_file(ciphertext_bytes: bytes, aes_key: bytes) -> bytes:
    """
    Decrypts ciphertext with AES-256 (Fernet).
    Raises InvalidToken if the key is wrong OR the ciphertext was tampered
    with (HMAC verification failure) — this is the integrity guarantee.
    """
    f = Fernet(aes_key)
    return f.decrypt(ciphertext_bytes)


# ---------------------------------------------------------------------------
# Convenience: full sender-side / receiver-side pipelines
# ---------------------------------------------------------------------------

def encrypt_document_for_receiver(plaintext_bytes: bytes, receiver_public_key_hex: str) -> dict:
    """
    Full sender-side pipeline (Steps 2-4 in the docs):
      1. generate a fresh AES session key
      2. wrap it with the receiver's ECC public key
      3. encrypt the document with the AES key

    Returns a dict with base64-encoded ciphertext and wrapped key, ready to
    be sent over the wire (e.g. as JSON) to the Flask backend. The raw AES
    key never appears in the return value.
    """
    aes_key = generate_aes_key()
    wrapped_key = wrap_aes_key(aes_key, receiver_public_key_hex)
    ciphertext = encrypt_file(plaintext_bytes, aes_key)

    return {
        "ciphertext_b64": base64.b64encode(ciphertext).decode(),
        "wrapped_key_b64": base64.b64encode(wrapped_key).decode(),
    }


def decrypt_document_as_receiver(
    ciphertext_b64: str, wrapped_key_b64: str, receiver_private_key_hex: str
) -> bytes:
    """
    Full receiver-side pipeline (Step 12 in the docs):
      1. unwrap the AES key using our ECC private key
      2. decrypt the document with the recovered AES key
    """
    ciphertext = base64.b64decode(ciphertext_b64)
    wrapped_key = base64.b64decode(wrapped_key_b64)

    aes_key = unwrap_aes_key(wrapped_key, receiver_private_key_hex)
    return decrypt_file(ciphertext, aes_key)


if __name__ == "__main__":
    # Quick self-test: round-trips a small "document" end to end.
    print("Running SafeDox encryption self-test...")

    sender_priv, sender_pub = generate_ecc_keypair()
    receiver_priv, receiver_pub = generate_ecc_keypair()

    original = b"This is a confidential SafeDox test document. %d" % os.getpid()

    packet = encrypt_document_for_receiver(original, receiver_pub)
    print(f"  Ciphertext size: {len(packet['ciphertext_b64'])} b64 chars")
    print(f"  Wrapped key size: {len(packet['wrapped_key_b64'])} b64 chars")

    recovered = decrypt_document_as_receiver(
        packet["ciphertext_b64"], packet["wrapped_key_b64"], receiver_priv
    )
    assert recovered == original, "Round-trip FAILED: plaintext mismatch"
    print("  Round-trip OK: decrypted content matches original")

    # Tamper test: flip a bit in the ciphertext and confirm it's rejected
    tampered = bytearray(base64.b64decode(packet["ciphertext_b64"]))
    tampered[10] ^= 0xFF
    tampered_b64 = base64.b64encode(bytes(tampered)).decode()
    try:
        decrypt_document_as_receiver(tampered_b64, packet["wrapped_key_b64"], receiver_priv)
        print("  TAMPER TEST FAILED: tampered ciphertext was accepted!")
    except InvalidToken:
        print("  Tamper test OK: modified ciphertext correctly rejected (HMAC)")

    # Wrong-key test: a third party's private key must NOT be able to unwrap
    wrong_priv, _ = generate_ecc_keypair()
    try:
        decrypt_document_as_receiver(packet["ciphertext_b64"], packet["wrapped_key_b64"], wrong_priv)
        print("  WRONG-KEY TEST FAILED: wrong private key was able to decrypt!")
    except Exception as e:
        print(f"  Wrong-key test OK: unauthorized key rejected ({type(e).__name__})")

    print("Self-test complete.")
