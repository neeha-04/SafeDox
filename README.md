# SafeDox

**Secure, view-limited document sharing using blockchain, IPFS and end-to-end encryption.**

SafeDox lets a sender share a PDF or Word document so that only the chosen receiver can open it, only a fixed number of times, and only until it expires. The file is encrypted in the sender's browser or phone before it leaves the device. The server and IPFS only ever see ciphertext. The view limit and revocation are enforced by a smart contract on the Ethereum Sepolia test network.

Final-year project (2025–26), Dept. of COmputer Science and Engineering (IoT, Cyberecurity including Bloackchain Technology), K.S. Institute of Technology, Bengaluru, affiliated to VTU.
The project won **2nd place at the KSIT project exhibition (31 Oct 2026)**.

**Team:** Neeharika S (team lead), Badareesh P, CS Jeevan Setty, Poorvi P

---

## How it works

**Sharing:** the sender's device encrypts the file and wraps the key for the receiver. The backend pins only the ciphertext on IPFS and records the CID, receiver and view limit on the Sepolia contract.

**Opening:** the backend verifies everything first and spends a view only if all checks pass. The receiver then decrypts the file on their own device.

```mermaid
sequenceDiagram
    autonumber
    actor S as Sender
    participant B as Backend (Flask)
    participant I as IPFS (Pinata)
    participant C as Sepolia contract
    actor R as Receiver
    Note over S: Encrypt file with AES-256-GCM, wrap the key for the receiver
    S->>B: Ciphertext, wrapped key, receiver, view limit
    B->>I: Pin ciphertext
    I-->>B: CID
    B->>C: Record CID, receiver, view limit
    R->>B: Open request
    B->>B: Check expiry and erase status
    B->>C: Read record, views left?
    B->>I: Fetch ciphertext
    B->>B: Recompute CID and compare with on-chain CID
    B->>C: Spend one view, only if every check passed
    B-->>R: Ciphertext and wrapped key
    Note over R: Decrypt on the device, view in the SafeDox viewer
```

Key design points:

- **End-to-end encryption.** AES-256-GCM for the file, ECDH (P-256) + HKDF-SHA256 to wrap the file key for the receiver. Private keys never leave the device. The key backup stored on the server is encrypted with a key derived from the user's password (PBKDF2, 310,000 iterations).
- **Verify before spend.** The backend checks expiry, erase status, the on-chain record and the file's integrity (the CID is recomputed locally and compared with the on-chain CID) before it consumes a view. A failed or tampered request never costs the receiver a view.
- **Tamper detection.** Any change to the stored ciphertext changes its CID, and AES-GCM authentication fails on decryption.
- **View limit 1–5 and expiry 24 h – 7 days.** The view counter is enforced by the smart contract. The 1–5 range and the expiry time are enforced by the backend.
- **Revoke and erase.** The sender can revoke access at any time. "Erase" unpins the file from IPFS and deletes the wrapped key, while the on-chain record stays as an audit trail.
- **Relayer wallet.** Users do not need a crypto wallet. One funded backend wallet signs the contract transactions, and a nonce lock keeps simultaneous sends from colliding.

## Repository layout

| Folder | What it is |
|---|---|
| `backend/` | Flask API (auth, upload, inbox, access, revoke, erase), Pinata and Sepolia services, local IPFS CID code, Postgres layer |
| `web/` | The web client, an installable PWA (Web Crypto API, PDF and Word viewer) |
| `app/` | Flutter Android app with the same accounts, keys and encryption as the web app |
| `contracts/` | `SafeDox.sol`, compiled ABI and bytecode, compile script, deployment notes |
| `backend/evaluation/` | Contract tests, tamper experiment, ciphertext-only check, erasure experiment |
| `.github/workflows/` | GitHub Action that tests the Dart crypto code and builds the Android APK |

## Tech stack

Python 3.11 · Flask · web3.py · Solidity 0.8.19 · Ethereum Sepolia · IPFS via Pinata · PostgreSQL (Neon) · JavaScript (Web Crypto API) · Flutter / Dart · Render (hosting) · GitHub Actions


## Run it locally

You need: Python 3.11+, a Pinata account (free tier), a Sepolia RPC URL (Alchemy or Infura), a deployed contract address and a funded Sepolia wallet for the relayer.

```bash
git clone https://github.com/<your-username>/SafeDox.git
cd SafeDox/backend
pip install -r requirements.txt
cp .env.example .env        # then fill in your own values
python app.py               # open http://localhost:5000
```

Environment variables (see `backend/.env.example`):

| Variable | Meaning |
|---|---|
| `SEPOLIA_RPC_URL` | Sepolia RPC endpoint |
| `CONTRACT_ADDRESS` | Address of the deployed `SafeDox` contract |
| `RELAYER_PRIVATE_KEY` | Private key of the funded relayer wallet (test ETH only) |
| `PINATA_JWT` | Pinata API token |
| `DATABASE_URL` | Postgres connection string (if not set, a local SQLite file is used) |

**Never commit `.env`.** It is already in `.gitignore`.

To deploy your own copy of the contract, see [`contracts/DEPLOY.md`](contracts/DEPLOY.md).

## Deploy

The repo includes a `render.yaml` blueprint for Render and a workflow that builds the Android APK. Steps are in [`DEPLOY.md`](DEPLOY.md).

## Tests and results

Run from `backend/evaluation/` (install `web3 eth-tester py-evm pytest` first):

```bash
python test_contract_lifecycle.py    # smart-contract tests on an in-memory chain
python eval_tamper.py                # 100 single-bit-flip tamper experiment
```

Measured results from the project report:

| Test | Result |
|---|---|
| Smart-contract tests (pytest, in-memory EVM) | 9 / 9 pass |
| Tamper detection (100 single-bit changes) | 100 / 100 detected, no false alarms |
| Backend functional checks | 14 / 14 pass |
| Live share → open → revoke cycles on Sepolia | 10 / 10 completed |
| Simultaneous sends (nonce lock) | 12 / 12 succeeded |
| Gas: share / open / revoke | 242,115 / 45,191 / 52,314 |
| Latency, median: share / open / revoke | 14.7 s / 24.1 s / 10.7 s |

Latency is mostly Sepolia block time.

## Limitations

- Runs on the Sepolia **test** network only. No real funds are involved, and it has not been security-audited.
- A receiver who can see the screen can still photograph it. The Android app blocks screenshots and screen recording, but a second camera cannot be stopped.
- Expiry and the 1–5 view range are enforced by the backend, not by the contract.
- IPFS erasure is eventual: unpinning removes our copy, but other nodes that already cached the file may keep it for a while. The on-chain record is permanent by design.
- The relayer is a single trusted backend wallet.
- The server identifies the caller of inbox and access requests by address after login, without per-request session tokens. Adding signed session tokens is the main next step before any real-world use.
- Render's free tier sleeps when idle, so the first request can be slow.

## Team and acknowledgements

Neeharika S (1KS23IC032, team lead), Badareesh P (1KS23IC011), CS Jeevan Setty (1KS23IC014), Poorvi P (1KS23IC039), K.S. Institute of Technology, Bengaluru.

Our review paper on this topic: *SafeDox: A Review on Secure Document Sharing Using Blockchain, IPFS, and End-to-End Encryption*, IJARCCE, Vol. 15, Issue 5, May 2026, DOI [10.17148/IJARCCE.2026.155216](https://doi.org/10.17148/IJARCCE.2026.155216).

Bundled third-party code keeps its own licences: PDF.js, Mammoth.js, IBM Plex and Source Serif fonts (SIL OFL), Liberation and Foxit fonts. See the `LICENSE*` files in `web/vendor/` and `web/fonts/`.
