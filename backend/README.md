# SafeDox Backend (Flask)

The lightweight coordinator layer: never sees plaintext, never holds
private keys, just relays ciphertext to IPFS and records access rules on
the SafeDox smart contract.

## Setup

```bash
cd backend
pip install -r requirements.txt --break-system-packages   # or use a venv
cp .env.example .env
# now edit .env — see contracts/DEPLOY.md for how to get each value
```

You need, in `.env`:
- `PINATA_JWT` — from https://app.pinata.cloud/developers/api-keys (free tier is enough)
- `SEPOLIA_RPC_URL` — free from Alchemy or Infura
- `CONTRACT_ADDRESS` — from deploying `contracts/SafeDox.sol` (see `contracts/DEPLOY.md`)
- `RELAYER_PRIVATE_KEY` — the backend's own funded Sepolia wallet (test ETH
  only, from a faucet — never a real-money wallet)

## Run

```bash
python3 app.py
```
Starts on `http://localhost:5000` by default. Health check:
```bash
curl http://localhost:5000/api/health
```

## What's tested vs. what isn't

**Tested in this sandbox** (no live network access to Sepolia/Pinata here,
so these were run against mocks/no-op paths):
- `encryption.py` — full round-trip, tamper-rejection, and wrong-key-rejection
  self-test passes (`python3 encryption.py`).
- `app.py` — all Flask routes smoke-tested with the test client: `/api/health`,
  `/api/register`, `/api/public_key/<addr>`, and `/api/upload` (confirmed it
  fails cleanly with a clear error when Pinata/chain aren't configured,
  rather than crashing).
- `contracts/SafeDox.sol` — compiles cleanly with solc 0.8.19, ABI generated.

**NOT tested — you must verify these yourself once you have real credentials:**
- An actual upload → Pinata → CID → on-chain write → on-chain read →
  IPFS fetch → CID verification round trip. This needs a funded Sepolia
  wallet and a real Pinata account, neither of which exist in this sandbox.
- `blockchain_service.py` against a real deployed contract (the ABI-loading
  and function-call code follows standard Web3.py v8 patterns, but hasn't
  been exercised against a live node).

Once your `.env` is filled in, a good first end-to-end test is:
```bash
python3 -c "
from blockchain_service import get_chain
c = get_chain()
print('Connected. Relayer address:', c.relayer_account.address)
"
```
then try a real `/api/upload` call with `curl` or Postman before wiring up
the mobile app, so you can debug backend issues in isolation.

## Endpoints

| Method & path | Purpose |
|---|---|
| `GET /api/health` | Status and `api_version` (the web client warns if it is older than it expects) |
| `GET /api/config` | Network name, block-explorer URL, contract address |
| `POST /api/auth/register` | Create account (username, password, address, public key, optional key backup) |
| `POST /api/auth/login` | Verify password; returns address, public key, key backup (if any) |
| `POST /api/auth/rekey` | New device without a backup: new public key, same address |
| `POST /api/auth/backup` | Store the password-encrypted private-key backup |
| `POST /api/auth/change_password` | Change password (re-encrypts the backup client-side) |
| `GET /api/user/<username>` | Resolve a username to address + public key |
| `POST /api/upload` | Receive ciphertext + wrapped key, pin to IPFS, record on-chain (accepts `receiver_username`, `allow_download`, `expires_in`) |
| `GET /api/inbox/<address>` | Documents shared with this address (with filename, sender username, status flags) |
| `GET /api/sent/<address>` | Documents this address has sent |
| `POST /api/prepare` | Start downloading + verifying a document in the background when the receiver clicks it (spends no view) |
| `POST /api/access` | Verify, tamper-check, spend one view, return ciphertext + wrapped key |
| `POST /api/revoke` | Sender revokes access (on-chain) |
| `POST /api/erase` | Sender erases the file from IPFS (right to erasure); on-chain record stays |
| `GET /api/history/<doc_id>` | Audit trail: share transaction and recorded opens |

Optional: `SAFEDOX_LOG_UPLOADS=1` prints size/entropy/first bytes of each upload (never content) to show the
server only receives ciphertext.

## Architecture note: why the backend holds a relayer wallet

See the comment at the top of `contracts/SafeDox.sol` — in short, this
avoids requiring every test user (your evaluators included) to fund their
own Sepolia wallet just to try the app. It's a standard simplification for
this style of academic demo; be ready to explain it if asked in your viva.
