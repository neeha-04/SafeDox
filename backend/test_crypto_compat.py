"""
test_crypto_compat.py

Run this FIRST, before wiring up the mobile app, to confirm the crypto
pipeline itself is sound on the Python side:

    cd backend
    pip install -r requirements.txt
    python test_crypto_compat.py

It also prints the byte layout of a sample wrapped key so you can sanity
check it against mobile/lib/services/crypto_service.dart's assumptions
(65-byte ephemeral pubkey + 16-byte nonce + 16-byte tag + ciphertext).
If your installed `eciespy` version uses different defaults, the printed
lengths will tell you immediately and you can adjust the Dart constants.
"""

from ecies.utils import generate_eth_key
from encryption import encrypt_document, decrypt_document

def main():
    receiver_key = generate_eth_key()
    receiver_private_hex = receiver_key.to_hex()
    receiver_public_hex = receiver_key.public_key.to_hex()

    sample_text = b"This is a confidential SafeDox test document.\n"

    ciphertext, wrapped_key = encrypt_document(sample_text, receiver_public_hex)

    print(f"Ciphertext length (base64 Fernet token bytes): {len(ciphertext)}")
    print(f"Wrapped key total length:                      {len(wrapped_key)}")
    print(f"  -> expected breakdown if eciespy defaults: 65 (ephemeral pubkey) "
          f"+ 16 (nonce) + 16 (tag) + N (AES-GCM ciphertext of the 44-char b64 session key)")
    print(f"  -> 65+16+16 = 97, so ciphertext-of-key portion should be "
          f"{len(wrapped_key) - 97} bytes\n")

    recovered = decrypt_document(ciphertext, wrapped_key, receiver_private_hex)

    assert recovered == sample_text, "Round-trip FAILED — recovered text does not match original"
    print("✅ Round trip succeeded — Python-side encrypt/decrypt pipeline is correct.")
    print("\nNext: run one real share -> access -> decrypt cycle through the Flutter app")
    print("and confirm the viewed document matches the original file exactly.")


if __name__ == "__main__":
    main()
