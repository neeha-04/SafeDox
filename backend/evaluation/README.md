# SafeDox evaluation (docs Section O — Expected Outcomes)

One script per outcome in the project documentation.

| Outcome | Script | Needs | How to run |
|---|---|---|---|
| 1. Only ciphertext reaches Flask / IPFS | `eval_ciphertext_only.py` | stored bytes + original file | `python eval_ciphertext_only.py --cid Qm… --plaintext original.pdf` |
| 2. 100% tamper detection (1-bit flips) | `eval_tamper.py` | nothing (offline) or Pinata (`--live`) | `python eval_tamper.py` |
| 3. Contract permission lifecycle | `test_contract_lifecycle.py` | nothing (in-memory EVM) | `python test_contract_lifecycle.py` |
| 4. Right to erasure + audit trail | `eval_erasure.py` | Pinata + Sepolia credentials in `backend/.env` | `python eval_erasure.py` |

Install once: `pip install web3 eth-tester py-evm pytest` (the rest is already in `requirements.txt`).

## Showing Outcome 1 end to end
1. Start the backend with `SAFEDOX_LOG_UPLOADS=1` (PowerShell: `$env:SAFEDOX_LOG_UPLOADS=1; python app.py`).
2. Send a known PDF through the web app. The terminal prints an `[evidence]` line per upload: size, entropy (~7.9+ bits/byte) and first bytes. It never logs content.
3. Copy the CID shown after sending, open the Pinata dashboard / gateway to show the stored object is binary, then run `eval_ciphertext_only.py --cid <CID> --plaintext <original file>`.

## Showing Outcome 4 in the app
Sent tab -> **Erase file** (unpins from Pinata). The **On-chain record** button still shows the CID, parties and view history afterwards; the receiver sees "File erased by sender".

## What was verified where
- `test_contract_lifecycle.py`: 9/9 pass on the repo's compiled contract (local in-memory chain).
- `eval_tamper.py` (offline): 100/100 distinct CIDs. The local CID code reproduces the reference CID for `hello world\n`. Run `--live` for the Pinata version.
- `eval_ciphertext_only.py`: passes on ciphertext produced by `web/crypto.js`; fails on a plaintext file (negative control).
- `eval_erasure.py`: logic checked with `--simulate` only. **It has not been run against live Pinata/Sepolia** — run it with your credentials for real evidence.
