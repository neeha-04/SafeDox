"""
Evaluation Outcome 1 — only ciphertext ever leaves the sender's device.

Docs (Section O): upload a known document -> inspect the Flask request payload
-> inspect what Pinata stored -> confirm it is indecipherable binary
ciphertext, not readable text.

Give it the bytes that were stored (download them from the Pinata gateway by
CID, or save the multipart 'ciphertext' part from the request) plus the
original plaintext, and it checks:
  1. no recognisable file signature (%PDF, PNG, JPEG, ZIP/DOCX, HTML ...)
  2. byte entropy is that of random data (a good cipher output)
  3. no fragment of the original plaintext appears anywhere in the stored bytes

    python eval_ciphertext_only.py --cid QmXyz... --plaintext contract.pdf
    python eval_ciphertext_only.py --file stored.bin --plaintext contract.pdf

To see the Flask side too, start the backend with SAFEDOX_LOG_UPLOADS=1 and
each upload prints its size, entropy and first bytes (never the content).
"""

import argparse
import math
import os
import sys
from collections import Counter
from pathlib import Path

SIGNATURES = {
    b"%PDF": "PDF", b"\x89PNG": "PNG", b"\xff\xd8\xff": "JPEG", b"GIF8": "GIF", b"PK\x03\x04": "ZIP/DOCX",
    b"<html": "HTML", b"<!DOC": "HTML", b"{\n": "JSON", b"RIFF": "RIFF/WebP", b"\xd0\xcf\x11\xe0": "legacy Office",
}


def entropy(data: bytes) -> float:
    n = len(data)
    return -sum(c / n * math.log2(c / n) for c in Counter(data).values())


def expected_random_entropy(n: int) -> float:
    """Average entropy of n uniformly random bytes (small samples score below 8.0)."""
    return 8 - 255 / (2 * n * math.log(2))


def load_bytes(args) -> bytes:
    if args.file:
        return Path(args.file).read_bytes()
    from dotenv import load_dotenv
    load_dotenv(Path(__file__).resolve().parents[1] / ".env")
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
    import ipfs_service
    print(f"Fetching {args.cid} from {ipfs_service.IPFS_GATEWAY} ...")
    return ipfs_service.fetch_ciphertext(args.cid)


def main():
    ap = argparse.ArgumentParser()
    src = ap.add_mutually_exclusive_group(required=True)
    src.add_argument("--file", help="stored/captured ciphertext bytes")
    src.add_argument("--cid", help="fetch the stored bytes from the IPFS gateway")
    ap.add_argument("--plaintext", required=True, help="the original document that was uploaded")
    args = ap.parse_args()

    stored = load_bytes(args)
    plain = Path(args.plaintext).read_bytes()
    n = len(stored)
    print(f"\nStored object: {n} bytes | first 16 bytes: {stored[:16].hex()}\n")

    results = []

    sig = next((name for magic, name in SIGNATURES.items() if stored.startswith(magic)), None)
    results.append(("No recognisable file signature", sig is None, f"found {sig} header" if sig else "none of the known file headers"))

    e, floor = entropy(stored), expected_random_entropy(n) - 0.05
    results.append(("Entropy matches random data", e >= floor, f"{e:.4f} bits/byte (random data of this size ≈ {floor + 0.05:.4f}; plain PDF/text is typically 4–7)"))

    step = 16
    windows = {plain[i:i + step] for i in range(0, max(len(plain) - step, 1), 64) if len(plain[i:i + step]) == step}
    leaked = sum(1 for w in windows if w in stored)
    results.append(("No plaintext fragments present", leaked == 0, f"{leaked} of {len(windows)} sampled 16-byte plaintext blocks found in stored bytes"))

    ratio = n / max(len(plain), 1)
    results.append(("Size is plaintext + small crypto overhead", 1.0 <= ratio < 1.05, f"{n} vs {len(plain)} bytes (x{ratio:.4f})"))

    ok = all(r[1] for r in results)
    for name, passed, detail in results:
        print(f"  [{'PASS' if passed else 'FAIL'}] {name}\n         {detail}")
    print(f"\nRESULT: {'PASS — stored data is indecipherable ciphertext' if ok else 'FAIL — stored data may expose plaintext'}")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
