import argparse, base64, os, statistics as st, time
import requests


def eth_addr():
    return "0x" + os.urandom(20).hex()


def timed(fn):
    t0 = time.perf_counter()
    r = fn()
    return time.perf_counter() - t0, r


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--server", required=True)
    ap.add_argument("--runs", type=int, default=10)
    ap.add_argument("--size-kb", type=int, default=1024)
    ap.add_argument("--rpc", default="")
    a = ap.parse_args()
    s = a.server.rstrip("/")

    t_warm, _ = timed(lambda: requests.get(s + "/api/health", timeout=120))
    print(f"warm-up / cold-start check: {t_warm:.1f} s")

    share_t, open_t, revoke_t, txs = [], [], [], []
    for i in range(a.runs):
        sender, receiver = eth_addr(), eth_addr()
        blob = os.urandom(a.size_kb * 1024)
        wrapped = base64.b64encode(os.urandom(97)).decode()

        def up():
            return requests.post(s + "/api/upload", timeout=300,
                                 files={"ciphertext": (f"bench{i}.pdf", blob)},
                                 data={"wrapped_key": wrapped, "sender": sender, "receiver": receiver,
                                       "view_limit": "2", "allow_download": "false"})
        dt, r = timed(up)
        if r.status_code != 200:
            print("upload failed:", r.status_code, r.text[:200]); continue
        j = r.json(); doc = j["doc_id"]; share_t.append(dt); txs.append(j.get("tx_hash"))

        dt, r = timed(lambda: requests.post(s + "/api/access", json={"doc_id": doc, "requester": receiver}, timeout=300))
        if r.status_code == 200: open_t.append(dt)
        else: print("access failed:", r.status_code, r.text[:200])

        dt, r = timed(lambda: requests.post(s + "/api/revoke", json={"doc_id": doc, "requester": sender}, timeout=300))
        if r.status_code == 200: revoke_t.append(dt)
        else: print("revoke failed:", r.status_code, r.text[:200])
        print(f"run {i+1}/{a.runs}: share {share_t[-1]:.1f}s" if share_t else "", flush=True)

    def row(name, v):
        if v: print(f"{name:<10} n={len(v):<3} median {st.median(v):6.1f} s   min {min(v):6.1f}   max {max(v):6.1f}")
    print("\n=== RESULTS (file size %d KB) ===" % a.size_kb)
    row("share", share_t); row("open", open_t); row("revoke", revoke_t)

    if a.rpc and txs:
        from web3 import Web3
        w3 = Web3(Web3.HTTPProvider(a.rpc))
        gas = [w3.eth.get_transaction_receipt(t).gasUsed for t in txs if t]
        if gas: print(f"share gas on Sepolia: median {st.median(gas):.0f}  (n={len(gas)})")


if __name__ == "__main__":
    main()