# SafeDox — requirements check

Source: `Synopsis.pdf` and `SafeDox_Project_Documentation.pdf` (Objectives 1–4, Phases 1–4, Lifecycle, Section O).

| # | Requirement in the documents | Where it lives | Status |
|---|---|---|---|
| 1 | Client-side AES-256 + ECC hybrid; fresh key per document; server never sees plaintext or the raw key | `web/crypto.js` (AES-256-GCM, ECDH key wrapping) | Done (web). *Docs name Fernet; the web client uses AES-GCM, an equivalent authenticated AES-256 mode.* |
| 2 | Per-user key pair on first launch; private key never leaves the device; public key registered with the backend | `web/crypto.js`, `web/storage.js`, `/api/auth/register` | Done |
| 3 | Ethereum address as the user's identity | generated at sign-up, stored permanently | Done. *Senders type a username; the backend resolves it to the address.* |
| 4 | Ciphertext uploaded to IPFS via Pinata; CID per document | `ipfs_service.upload_ciphertext` | Done |
| 5 | Tamper detection: recompute the CID of the downloaded file, compare with the on-chain CID, deny on mismatch | `/api/access` (`verify_cid`) + AES-GCM authentication in the browser | Done (check runs on the backend before the file is released) |
| 6 | Smart contract stores CID, sender, receiver, view limit, remaining views, revoked flag | `contracts/SafeDox.sol` | Done; lifecycle tests pass |
| 7 | `shareDocument` / `accessDocument` / `revokeAccess` | contract + `blockchain_service.py` | Done |
| 8 | Sender flow: pick file, enter receiver, set view limit, "Document shared! N views remaining" | Share page | Done |
| 9 | Receiver flow: "My Documents" with views remaining; open in the SafeDox viewer; "View limit reached" on the next attempt | My Documents page, in-page viewer | Done |
| 10 | Sender can revoke before the limit is reached | Sent tab -> Revoke | Done |
| 11 | **Right to erasure:** unpin from Pinata; file unavailable; on-chain record intact | Sent tab -> Erase file, `/api/erase`, On-chain record view | Done |
| 11b | Transactions "permanent and publicly auditable"; complete sharing + access audit trail | Recorded on-chain and in `/api/history`; the UI shows only a plain "Details" view (CIDs/Etherscan hidden at your request) | Done |
| 12 | End-to-end evaluation (Objective 4: ciphertext-only, 100 bit-flips, contract lifecycle, erasure) | — | **Skipped at your request** (scripts were delivered earlier in `backend/evaluation/`) |
| 13 | Mobile (Flutter) app | `app/` | Done: register/login, inbox, send, sent (revoke/erase), offline downloads, PDF + Word viewer, screenshot blocking. Same account and crypto as the web app. |

## Your own requests (not in the PDFs)
Auto-open Chrome, view-only by default with sender-enabled download, usernames, light/dark mode, password strength + show/hide, "How it works" tab, installable app.

## Extras beyond the documents (all switched ON at your request)
Encryption-key backup (log in on any browser/device and keep your documents), time-based expiry, new-document notifications and badge, inbox search and filters, welcome tour, change password.
Each is a flag at the top of `web/app.js` (`FEATURES`, `FEATURE_KEY_BACKUP`); set one to `false` to hide it.
Note for your viva: expiry is enforced by the Flask server, **not** the smart contract, and the documents present time-only expiry as a weakness of other platforms. Consider turning it off for the demo.
