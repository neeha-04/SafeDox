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
import threading
from concurrent.futures import ThreadPoolExecutor, as_completed

import requests

PINATA_PIN_URL = "https://api.pinata.cloud/pinning/pinFileToIPFS"
PINATA_UNPIN_URL = "https://api.pinata.cloud/pinning/unpin"
# Public gateway fallback if you don't want to use Pinata's own gateway.
IPFS_GATEWAY = os.environ.get("IPFS_GATEWAY", "https://gateway.pinata.cloud/ipfs")


# Extra public gateways, used only if the primary one is slow or failing. Safe because the
# caller verifies every download against the on-chain CID before trusting it.
FALLBACK_GATEWAYS = ["https://ipfs.io/ipfs", "https://dweb.link/ipfs", "https://w3s.link/ipfs"]
FALLBACK_DELAY_SECONDS = 4  # start the next gateway this much later if nobody has answered yet


class IPFSError(Exception):
    pass


class ContentMismatch(IPFSError):
    """A gateway answered, but no answer matched the expected CID. `data` holds the first answer."""

    def __init__(self, message: str, data: bytes):
        super().__init__(message)
        self.data = data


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
    try:
        response = requests.post(PINATA_PIN_URL, files=files, headers=_pinata_headers(), timeout=(10, 120))
    except requests.RequestException as e:
        raise IPFSError(f"Could not reach Pinata ({type(e).__name__}). Check your internet connection and try again.") from e

    if response.status_code != 200:
        raise IPFSError(f"Pinata upload failed ({response.status_code}): {response.text}")

    cid = response.json().get("IpfsHash")
    if not cid:
        raise IPFSError(f"Pinata response missing IpfsHash: {response.text}")
    return cid


def _get_one(gateway: str, cid: str, delay: float, cancel: threading.Event) -> bytes:
    if delay and cancel.wait(delay):
        raise IPFSError("cancelled")  # another gateway already delivered
    try:
        response = requests.get(f"{gateway.rstrip('/')}/{cid}", timeout=(5, 25))
    except requests.RequestException as e:
        raise IPFSError(f"{gateway}: {type(e).__name__}") from e
    if response.status_code != 200:
        raise IPFSError(f"{gateway}: HTTP {response.status_code}")
    return response.content


def fetch_ciphertext(cid: str, verify=None) -> bytes:
    """
    Downloads encrypted document bytes from IPFS by CID.

    The configured gateway is tried first; if it has not answered after a few
    seconds the fallback gateways are started too and the first answer that
    passes `verify` wins. `verify(bytes) -> bool` is the tamper check (does
    these bytes hash to the on-chain CID?), so a wrong or hostile gateway can
    never get its content accepted.

    Raises IPFSError if nothing could be downloaded (network/timeouts/404) and
    ContentMismatch if gateways answered but nothing matched the CID.
    """
    primary = IPFS_GATEWAY.rstrip("/")
    gateways = [primary] + [g for g in FALLBACK_GATEWAYS if g.rstrip("/") != primary]
    cancel = threading.Event()
    pool = ThreadPoolExecutor(max_workers=len(gateways))
    futures = {pool.submit(_get_one, g, cid, i * FALLBACK_DELAY_SECONDS, cancel): g for i, g in enumerate(gateways)}
    errors: list[str] = []
    first_bad: bytes | None = None
    try:
        for future in as_completed(futures):
            try:
                data = future.result()
            except IPFSError as e:
                errors.append(str(e))
                continue
            if verify is not None and not verify(data):
                errors.append(f"{futures[future]}: content did not match the CID")
                first_bad = first_bad if first_bad is not None else data
                continue
            return data
    finally:
        cancel.set()
        pool.shutdown(wait=False, cancel_futures=True)

    if first_bad is not None:
        raise ContentMismatch(f"IPFS content for {cid} did not match its CID", first_bad)
    raise IPFSError(f"IPFS fetch failed for CID {cid}: " + "; ".join(errors))


def unpin(cid: str) -> None:
    """
    Removes the pin for a CID (used to honor a 'right to erasure' request —
    see docs Section C, problem #5). The content may remain briefly cached
    on other IPFS nodes, but Pinata will stop guaranteeing its persistence
    and it will eventually be garbage-collected network-wide. The on-chain
    audit trail (that a document with this CID once existed) is untouched.
    """
    try:
        response = requests.delete(f"{PINATA_UNPIN_URL}/{cid}", headers=_pinata_headers(), timeout=(10, 30))
    except requests.RequestException as e:
        raise IPFSError(f"Could not reach Pinata ({type(e).__name__}). Check your internet connection and try again.") from e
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
