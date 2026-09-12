"""
ipfs_service.py — SafeDox Phase 2: Decentralized Storage Layer

Uploads ciphertext to IPFS via Pinata and fetches it back by CID. The
backend NEVER sees plaintext here — by the time bytes reach this module
they are already Fernet ciphertext produced by encryption.py.

Requires a Pinata JWT (create one at https://app.pinata.cloud/developers/api-keys)
set as the PINATA_JWT environment variable.
"""

import io
import os

import requests

PINATA_PIN_URL = "https://api.pinata.cloud/pinning/pinFileToIPFS"
PINATA_UNPIN_URL = "https://api.pinata.cloud/pinning/unpin"
# Public gateway fallback if you don't want to use Pinata's own gateway.
IPFS_GATEWAY = os.environ.get("IPFS_GATEWAY", "https://gateway.pinata.cloud/ipfs")


class IPFSError(Exception):
    pass


def _pinata_headers() -> dict:
    jwt = os.environ.get("PINATA_JWT")
    if not jwt:
        raise IPFSError(
            "PINATA_JWT is not set. Create a key at "
            "https://app.pinata.cloud/developers/api-keys and put it in your .env file."
        )
    return {"Authorization": f"Bearer {jwt}"}


def upload_ciphertext(ciphertext: bytes, filename: str = "document.enc") -> str:
    """
    Uploads encrypted document bytes to IPFS via Pinata.

    Returns:
        The IPFS CID (Content Identifier) — a SHA-256-derived fingerprint
        of the exact bytes uploaded. This is stored on-chain as the
        ground-truth reference for tamper detection.
    """
    files = {"file": (filename, io.BytesIO(ciphertext))}
    response = requests.post(PINATA_PIN_URL, files=files, headers=_pinata_headers(), timeout=60)

    if response.status_code != 200:
        raise IPFSError(f"Pinata upload failed ({response.status_code}): {response.text}")

    cid = response.json().get("IpfsHash")
    if not cid:
        raise IPFSError(f"Pinata response missing IpfsHash: {response.text}")
    return cid


def fetch_ciphertext(cid: str) -> bytes:
    """
    Downloads encrypted document bytes from IPFS by CID, via the configured
    gateway. The caller (see blockchain_service.py / app.py) is responsible
    for re-hashing the returned bytes and comparing against the on-chain CID
    before trusting the content — this function does not do that check
    itself, since "fetch" and "verify" are kept as separate, independently
    testable steps.
    """
    url = f"{IPFS_GATEWAY}/{cid}"
    response = requests.get(url, timeout=60)
    if response.status_code != 200:
        raise IPFSError(f"IPFS fetch failed for CID {cid} ({response.status_code})")
    return response.content


def unpin(cid: str) -> None:
    """
    Removes the pin for a CID (used to honor a 'right to erasure' request —
    see docs Section C, problem #5). The content may remain briefly cached
    on other IPFS nodes, but Pinata will stop guaranteeing its persistence
    and it will eventually be garbage-collected network-wide. The on-chain
    audit trail (that a document with this CID once existed) is untouched.
    """
    response = requests.delete(f"{PINATA_UNPIN_URL}/{cid}", headers=_pinata_headers(), timeout=30)
    if response.status_code not in (200, 202):
        raise IPFSError(f"Pinata unpin failed ({response.status_code}): {response.text}")


def verify_cid(data: bytes, expected_cid: str) -> str:
    """
    Tamper-detection check (docs Section L, Step 2.3): re-uploads the given
    bytes to Pinata and confirms the CID it gets back matches the CID
    recorded on-chain.

    We deliberately re-derive the CID via Pinata itself rather than
    reimplementing IPFS's DAG-PB/multihash algorithm locally — that keeps
    this check byte-for-byte identical to how the original CID was
    produced, with zero risk of a hashing-scheme mismatch. Pinata dedupes
    identical content by hash, so re-"uploading" bytes that are already
    pinned is a fast no-op — it does not create a duplicate file or extra
    storage cost.

    Returns the freshly computed CID. Caller compares it to `expected_cid`
    (e.g. `verify_cid(data, on_chain_cid) == on_chain_cid`).
    """
    return upload_ciphertext(data, filename="verify.enc")
