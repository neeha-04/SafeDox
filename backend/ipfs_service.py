"""
ipfs_service.py — Module 3 (Upload Module)

Talks to Pinata's REST API to pin the encrypted payload on IPFS and,
on revocation, to unpin it. Treats the payload as an opaque binary blob.
"""

import os
import requests

PINATA_BASE_URL = "https://api.pinata.cloud"


def _headers():
    jwt = os.environ.get("PINATA_JWT")
    if not jwt:
        raise RuntimeError("PINATA_JWT is not set in the environment (.env)")
    return {"Authorization": f"Bearer {jwt}"}


def upload_to_ipfs(payload_bytes: bytes, filename: str = "safedox_payload.bin") -> str:
    """
    Uploads the combined ciphertext+wrapped-key blob to Pinata.
    Returns the CID (Content Identifier).
    """
    url = f"{PINATA_BASE_URL}/pinning/pinFileToIPFS"
    files = {"file": (filename, payload_bytes)}
    response = requests.post(url, headers=_headers(), files=files, timeout=60)
    response.raise_for_status()
    data = response.json()
    return data["IpfsHash"]  # this is the CID


def fetch_from_ipfs(cid: str, gateway: str = None) -> bytes:
    """
    Retrieves the encrypted payload from an IPFS gateway using its CID.
    """
    gateway = gateway or os.environ.get("PINATA_GATEWAY", "https://gateway.pinata.cloud/ipfs")
    url = f"{gateway}/{cid}"
    response = requests.get(url, timeout=60)
    response.raise_for_status()
    return response.content


def unpin_from_ipfs(cid: str) -> None:
    """
    Called during Algorithm 4 Step 5 (optional) when the sender revokes access
    and also wants the file physically removed from Pinata's pin set.
    """
    url = f"{PINATA_BASE_URL}/pinning/unpin/{cid}"
    response = requests.delete(url, headers=_headers(), timeout=30)
    response.raise_for_status()
