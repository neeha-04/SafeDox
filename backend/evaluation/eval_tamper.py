"""
Evaluation Outcome 2 — 100% tamper-detection accuracy.

Docs (Section O): an automated script modifies a file by exactly ONE bit,
compares the resulting CID to the original, and expects 100 out of 100
modified files to produce completely distinct CIDs.

Two modes:
  default  Computes the real IPFS CIDv0 locally (ipfs_cid.py, verified against
           the reference CID for "hello world\\n"). Works offline. Files are
           random bytes the size of encrypted documents, <= 256 KiB.
  --live   Uploads each original and each 1-bit-modified file to Pinata and
           compares the CIDs Pinata returns. This is the exact method in the
           docs. Needs PINATA_JWT in backend/.env. Takes a few minutes for 100.

Also demonstrates the app's actual defence: "recompute the CID of the
downloaded bytes and compare to the CID stored on-chain; mismatch => deny".

    python eval_tamper.py              # 100 files, offline
    python eval_tamper.py --n 100 --live
"""

import argparse
import json
import os
import random
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from ipfs_cid import cid_v0  # noqa: E402


def flip_one_bit(data: bytes, rng: random.Random) -> bytes:
    i = rng.randrange(len(data))
    bit = 1 << rng.randrange(8)
    out = bytearray(data)
    out[i] ^= bit
    assert out != data and sum(bin(a ^ b).count("1") for a, b in zip(out, data)) == 1  # exactly one bit differs
    return bytes(out)


def get_cid_fn(live: bool):
    if not live:
        return cid_v0
    from dotenv import load_dotenv
    load_dotenv(Path(__file__).resolve().parents[1] / ".env")
    import ipfs_service
    return lambda data: ipfs_service.upload_ciphertext(data, filename="tamper-eval.enc")


def app_would_grant_access(on_chain_cid: str, downloaded: bytes, cid_fn) -> bool:
    """The app's integrity gate: recompute the CID of what was downloaded."""
    return cid_fn(downloaded) == on_chain_cid


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--n", type=int, default=100, help="number of files (default 100, as in the docs)")
    ap.add_argument("--live", action="store_true", help="use Pinata instead of local CID computation")
    ap.add_argument("--seed", type=int, default=2026)
    args = ap.parse_args()

    rng = random.Random(args.seed)
    cid_fn = get_cid_fn(args.live)
    mode = "LIVE (Pinata)" if args.live else "OFFLINE (local IPFS CIDv0)"
    print(f"Tamper-detection experiment — {args.n} files, one random bit flipped in each — mode: {mode}\n")

    rows, distinct, denied, deterministic = [], 0, 0, 0
    for k in range(1, args.n + 1):
        data = bytes(rng.randrange(256) for _ in range(rng.randrange(1_000, 200_000)))
        original = cid_fn(data)
        tampered = flip_one_bit(data, rng)
        modified = cid_fn(tampered)

        differ = modified != original
        distinct += differ
        deterministic += cid_fn(data) == original                      # same bytes -> same CID
        denied += not app_would_grant_access(original, tampered, cid_fn)  # app rejects the tampered download
        diff_chars = sum(a != b for a, b in zip(original, modified))
        rows.append({"file": k, "bytes": len(data), "original_cid": original, "modified_cid": modified, "distinct": differ})
        if k <= 5 or k == args.n:
            print(f"  file {k:>3}  {len(data):>7} B  {original}  ->  {modified}   {'DIFFERENT' if differ else 'SAME  <-- FAIL'}  ({diff_chars}/{len(original)} chars differ)")
        elif k == 6:
            print("  ...")
        if args.live:
            time.sleep(0.2)

    ok = distinct == args.n and denied == args.n and deterministic == args.n
    print(f"\nDistinct CID after 1-bit change : {distinct}/{args.n}  ({100 * distinct / args.n:.0f}%)")
    print(f"Tampered download denied by app : {denied}/{args.n}")
    print(f"Unmodified file -> same CID     : {deterministic}/{args.n}")
    print(f"\nRESULT: {'PASS' if ok else 'FAIL'} — {'100% tamper-detection sensitivity' if ok else 'some modifications went undetected'}")

    out = Path(__file__).with_name("tamper_results.json")
    out.write_text(json.dumps({"mode": mode, "n": args.n, "distinct": distinct, "denied": denied, "results": rows}, indent=2))
    print(f"Details saved to {out.name}")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
