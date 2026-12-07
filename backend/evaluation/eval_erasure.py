"""
Evaluation Outcome 4 — right to erasure with the audit trail intact.

Docs (Section O): unpin a file via the Pinata API -> try to fetch it from an
IPFS gateway -> confirm it is gone (gateway 404) -> confirm the Ethereum record
(sharing event, CID, access history) is still fully intact.

This script runs exactly that against LIVE Pinata and Sepolia (credentials from
backend/.env), end to end:

  1. upload a ciphertext-like blob to Pinata            -> CID
  2. record the share on-chain, then open it once        -> access history exists
  3. fetch from the gateway                              -> expect HTTP 200
  4. unpin through the Pinata API                        (right to erasure)
  5. fetch from the gateway again (polls up to --wait s) -> expect HTTP 404
  6. read the on-chain record again                      -> expect it IDENTICAL

    python eval_erasure.py                 # live
    python eval_erasure.py --simulate      # logic check only, no network (NOT evidence)

Note: public gateways can serve a cached copy for a while after unpinning. If
step 5 still returns 200, raise --wait or re-run; the pin itself is gone.
"""

import argparse
import os
import secrets
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))


class Simulated:
    """In-memory stand-ins so the script's own logic can be checked offline."""

    def __init__(self):
        self.blobs, self.docs = {}, {}
        self.IPFS_GATEWAY = "simulated://gateway"

    def upload_ciphertext(self, data, filename="x"):
        cid = "QmSim" + secrets.token_hex(20)
        self.blobs[cid] = data
        return cid

    def gateway_status(self, cid):
        return 200 if cid in self.blobs else 404

    def unpin(self, cid):
        self.blobs.pop(cid, None)

    def share_document(self, sender, receiver, cid, view_limit):
        i = len(self.docs) + 1
        self.docs[i] = dict(doc_id=i, cid=cid, sender=sender, receiver=receiver, view_limit=view_limit, views_remaining=view_limit, revoked=False, timestamp=int(time.time()))
        return i

    def access_document(self, doc_id, requester):
        self.docs[doc_id]["views_remaining"] -= 1

    def get_document_info(self, doc_id):
        return dict(self.docs[doc_id])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--simulate", action="store_true", help="offline logic check — not real evidence")
    ap.add_argument("--wait", type=int, default=120, help="seconds to keep polling the gateway for the 404")
    args = ap.parse_args()

    if args.simulate:
        sim = Simulated()
        upload, unpin, status, chain = sim.upload_ciphertext, sim.unpin, sim.gateway_status, sim
        print("*** SIMULATION: no real Pinata or Sepolia involved — this only checks the script's logic ***\n")
    else:
        from dotenv import load_dotenv
        load_dotenv(Path(__file__).resolve().parents[1] / ".env")
        import requests
        import ipfs_service
        from blockchain_service import get_chain
        upload, unpin = ipfs_service.upload_ciphertext, ipfs_service.unpin
        status = lambda cid: requests.get(f"{ipfs_service.IPFS_GATEWAY}/{cid}", timeout=30).status_code  # noqa: E731
        chain = get_chain()

    sender = "0x" + secrets.token_hex(20)
    receiver = "0x" + secrets.token_hex(20)
    checks = []

    blob = secrets.token_bytes(4096)  # stands in for an encrypted document
    cid = upload(blob, filename="erasure-eval.enc")
    print(f"1. Uploaded ciphertext -> CID {cid}")

    doc_id = chain.share_document(sender, receiver, cid, 1)
    chain.access_document(doc_id, receiver)
    before = chain.get_document_info(doc_id)
    print(f"2. Shared on-chain as document #{doc_id} and opened once: {before}")

    s1 = status(cid)
    checks.append(("File available on IPFS before unpinning (HTTP 200)", s1 == 200, f"HTTP {s1}"))
    print(f"3. Gateway before unpin: HTTP {s1}")

    unpin(cid)
    print("4. Unpinned via Pinata API")

    deadline, s2 = time.time() + args.wait, None
    while True:
        s2 = status(cid)
        if s2 in (403, 404, 410) or time.time() > deadline:
            break
        print(f"   gateway still returns {s2}, waiting ...")
        time.sleep(5)
    checks.append(("File unavailable after unpinning (gateway refuses: 403/404/410)", s2 in (403, 404, 410), f"HTTP {s2}"))
    print(f"5. Gateway after unpin: HTTP {s2}")

    after = chain.get_document_info(doc_id)
    checks.append(("On-chain record intact (CID, parties, limits, history)", after == before, "identical before and after" if after == before else f"CHANGED: {after}"))
    checks.append(("On-chain CID still equals the erased file's CID", after["cid"] == cid, after["cid"]))
    print(f"6. On-chain record after erasure: {after}")

    print()
    for name, ok, detail in checks:
        print(f"  [{'PASS' if ok else 'FAIL'}] {name} — {detail}")
    ok = all(c[1] for c in checks)
    contract = os.environ.get("CONTRACT_ADDRESS")
    if contract and not args.simulate:
        print(f"\nAudit trail (events) on Etherscan: https://sepolia.etherscan.io/address/{contract}#events")
    print(f"\nRESULT: {'PASS' if ok else 'FAIL'}{' (SIMULATION ONLY)' if args.simulate else ''}")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
