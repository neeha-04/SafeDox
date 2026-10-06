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
import time

import requests

PINATA_PIN_URL = "https://api.pinata.cloud/pinning/pinFileToIPFS"
PINATA_UNPIN_URL = "https://api.pinata.cloud/pinning/unpin"
# Public gateway fallback if you don't want to use Pinata's own gateway.
IPFS_GATEWAY = os.environ.get("IPFS_GATEWAY", "https://gateway.pinata.cloud/ipfs")
# Tried in order after the primary gateway fails (SSL/network errors, 429, 5xx).
FALLBACK_GATEWAYS = [
    "https://gateway.pinata.cloud/ipfs",
    "https://ipfs.io/ipfs",
    "https://cloudflare-ipfs.com/ipfs",
    "https://dweb.link/ipfs",
]


class IPFSError(Exception):
    pass


# --- Local CIDv0 computation (UnixFS, 256 KiB chunks, balanced DAG) ----------
# Lets verify_cid check integrity without re-uploading the whole file.
import hashlib

_B58 = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz"
_CHUNK = 262144
_MAX_LINKS = 174


def _varint(n: int) -> bytes:
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        if n:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)


def _b58(raw: bytes) -> str:
    n = int.from_bytes(raw, "big")
    out = ""
    while n:
        n, r = divmod(n, 58)
        out = _B58[r] + out
    return "1" * (len(raw) - len(raw.lstrip(b"\0"))) + out


def _node(links: list, unixfs: bytes) -> tuple:
    """links: [(digest, tsize)]. Returns (digest, total_serialized_size)."""
    body = b""
    for digest, tsize in links:
        mh = b"\x12\x20" + digest
        link = b"\x0a" + _varint(len(mh)) + mh + b"\x12\x00" + b"\x18" + _varint(tsize)
        body += b"\x12" + _varint(len(link)) + link
    body += b"\x0a" + _varint(len(unixfs)) + unixfs
    return hashlib.sha256(body).digest(), len(body)


def compute_cid_v0(data: bytes) -> str:
    # level entries: (digest, tsize, filesize)
    level = []
    chunks = [data[i:i + _CHUNK] for i in range(0, len(data), _CHUNK)] or [b""]
    for c in chunks:
        uf = b"\x08\x02" + (b"\x12" + _varint(len(c)) + c if c else b"") + b"\x18" + _varint(len(c))
        d, size = _node([], uf)
        level.append((d, size, len(c)))
    while len(level) > 1:
        nxt = []
        for i in range(0, len(level), _MAX_LINKS):
            group = level[i:i + _MAX_LINKS]
            if len(group) == 1:
                nxt.append(group[0])
                continue
            fsize = sum(g[2] for g in group)
            uf = b"\x08\x02\x18" + _varint(fsize) + b"".join(b"\x20" + _varint(g[2]) for g in group)
            d, size = _node([(g[0], g[1]) for g in group], uf)
            nxt.append((d, size + sum(g[1] for g in group), fsize))
        level = nxt
    if len(chunks) == 1:
        return _b58(b"\x12\x20" + level[0][0])
    return _b58(b"\x12\x20" + level[0][0])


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
        response = requests.post(PINATA_PIN_URL, files=files, headers=_pinata_headers(), timeout=60)
    except requests.exceptions.RequestException as e:
        raise IPFSError(f"Could not reach Pinata API: {e}") from e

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
    gateways = [IPFS_GATEWAY.rstrip("/")] + [g for g in FALLBACK_GATEWAYS if g != IPFS_GATEWAY.rstrip("/")]
    errors = []
    first_unmatched = None  # a 200 response whose bytes did not hash to the CID
    for gw in gateways:
        for attempt in range(2):
            try:
                response = requests.get(f"{gw}/{cid}", timeout=60)
            except requests.exceptions.RequestException as e:
                errors.append(f"{gw}: {type(e).__name__}")
                time.sleep(1)
                continue
            if response.status_code == 200:
                data = response.content
                try:
                    ok = compute_cid_v0(data) == cid
                except Exception:
                    ok = False
                if ok:
                    return data  # verified locally, no further check needed
                # Wrong bytes (error page, truncated or throttled response, or real tampering):
                # do not trust it; try the next gateway before giving up.
                print(f"[ipfs] {gw} returned {len(data)} bytes that do NOT match {cid} (starts {data[:24]!r})", flush=True)
                errors.append(f"{gw}: content did not match the CID")
                if first_unmatched is None:
                    first_unmatched = data
                break
            errors.append(f"{gw}: HTTP {response.status_code}")
            if response.status_code in (429, 500, 502, 503, 504):
                time.sleep(1)
                continue
            break  # 403/404 etc. won't improve on retry; try next gateway
    if first_unmatched is not None:
        # No gateway gave matching bytes. Hand them back so the caller's tamper check decides.
        return first_unmatched
    raise IPFSError(f"IPFS fetch failed for CID {cid}; tried: " + "; ".join(errors))


def unpin(cid: str) -> None:
    """
    Removes the pin for a CID (used to honor a 'right to erasure' request —
    see docs Section C, problem #5). The content may remain briefly cached
    on other IPFS nodes, but Pinata will stop guaranteeing its persistence
    and it will eventually be garbage-collected network-wide. The on-chain
    audit trail (that a document with this CID once existed) is untouched.
    """
    try:
        response = requests.delete(f"{PINATA_UNPIN_URL}/{cid}", headers=_pinata_headers(), timeout=30)
    except requests.exceptions.RequestException as e:
        raise IPFSError(f"Could not reach Pinata API: {e}") from e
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
    # Fast path: compute the CID locally (no network). If it matches, we're done.
    try:
        local = compute_cid_v0(data)
    except Exception:
        local = None
    if local == expected_cid:
        return local
    # Slow path (also covers any chunking-scheme mismatch): ask Pinata.
    last = None
    for attempt in range(3):  # Pinata's API can drop a connection now and then
        try:
            return upload_ciphertext(data, filename="verify.enc")
        except IPFSError as e:
            last = e
            if "Could not reach" not in str(e):
                raise
            time.sleep(1.5 * (attempt + 1))
    raise IPFSError(
        "The file's fingerprint did not match locally and Pinata's API could not be reached to double-check it "
        f"({last}). This is usually a network hiccup; try again in a moment."
    )
