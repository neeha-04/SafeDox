# SafeDox — secure document sharing with enforced view limits

SafeDox lets you share a document that **opens only as many times as you allow**, after which it is
permanently locked. Files are encrypted on the sender's device, stored on IPFS (Pinata), and the rules
(who may open it, how many times, revoked or not) live in a smart contract on Ethereum Sepolia.

> Project: *SafeDox — A Secure Mobile Application for Document Sharing* (K S Institute of Technology, BIC685).
> See `REQUIREMENTS_CHECK.md` for how each requirement in the project documents maps to the code.

## Layout

| Folder | What it is |
|---|---|
| `web/` | The web client and installable app (PWA): HTML/CSS/JS, no build step. Served by Flask. |
| `backend/` | Flask API: accounts, IPFS upload (Pinata), blockchain bridge (Web3.py), SQLite metadata. |
| `contracts/` | `SafeDox.sol`, compiled ABI/bytecode, deploy guide. |
| `mobile/` | Flutter client (not updated for the web features; see `mobile/README.md`). |

## Run it

```bash
cd backend
python -m venv venv && venv\Scripts\activate        # macOS/Linux: source venv/bin/activate
pip install -r requirements.txt
copy .env.example .env                               # fill in the values (see contracts/DEPLOY.md)
python app.py                                        # opens Chrome at http://localhost:5000
```

Set `NO_BROWSER=1` to stop it opening a browser. After updating files, **stop and restart** `python app.py`
(Python doesn't reload on its own). The page shows a red banner if the running backend is older than the web files.

## What the app does

- **Accounts by username.** You sign up with a username + password; your permanent SafeDox (Ethereum-format)
  address is created for you. People send to `@username`, not to an address.
- **Share:** pick a file, enter `@username`, set the view limit (and optionally expiry), choose whether the
  receiver may download. The file is encrypted in your browser (AES-256) and the AES key is wrapped for the
  receiver with elliptic-curve cryptography. Only ciphertext leaves your device.
- **My Documents:** shows what was shared with you and how many views remain. Opening uses one view,
  recorded on-chain. Documents open **inside SafeDox, view-only by default**; no download button appears unless
  the sender allowed it. The viewer blocks copy/save/print shortcuts and watermarks pages with your username.
- **Tamper detection:** before a file is released, the backend recomputes its IPFS CID and compares it with the
  CID stored on-chain. A mismatch blocks access ("TAMPER DETECTED"). Decryption also fails if any bit changes.
- **Revoke / erase:** from the Sent tab a sender can revoke access at any time, or **erase the file** from IPFS
  (right to erasure). The blockchain record stays as the audit trail.
- **On-chain record:** every sent document shows its CID, parties, views, status, the share **transaction**
  and each recorded **open**, with links to Etherscan.
- **Key backup:** your encryption key is stored in your browser; a copy encrypted with your password is
  kept so you can log in on any browser/device and still open your documents.
- **Also:** Home dashboard, "How it works" (Learn) tab, light/dark/system theme, password strength meter,
  inbox search/filters, new-document notifications, change password, welcome tour, installable app that opens
  offline. Optional features are switches at the top of `web/app.js` (`FEATURES`, `FEATURE_KEY_BACKUP`).

## Where this deliberately differs from the written documents

| Documents say | Web client does | Why |
|---|---|---|
| ECC on secp256k1 (ECIES) | ECDH on **P-256** + HKDF | Browsers' Web Crypto has no secp256k1. |
| Fernet (AES-CBC + HMAC) | **AES-256-GCM** (authenticated) | Native, equivalent integrity; Fernet is actually AES-128. |
| Address derived from the ECC key | Random 20-byte address stored with the account | Contract only needs a well-formed address. |
| App recomputes the CID | The **backend** recomputes it before releasing the file | Needs the Pinata upload API. |
| Mobile (Flutter) app | Installable web app | The Flutter app can't read web-encrypted documents (different curve). |

## Deploying as an app

See `web/DEPLOY_AS_APP.md` (PWA install, Render deployment, store packaging, and what must be hardened first —
notably API session tokens and a persistent database).
