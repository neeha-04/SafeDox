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

See the module docstring at the top of `app.py` for the full list with
request/response shapes.

**New: username/password accounts** (`/api/auth/register`, `/api/auth/login`)
sit on top of the existing address/public-key system — they don't replace
it. See the docstring at the top of `database.py` for exactly what login
does and doesn't guarantee (short version: it verifies who you are and
looks up your on-chain address, but it never stores or returns your
private key — that still only ever lives on whichever device generated it).

## Architecture note: why the backend holds a relayer wallet

See the comment at the top of `contracts/SafeDox.sol` — in short, this
avoids requiring every test user (your evaluators included) to fund their
own Sepolia wallet just to try the app. It's a standard simplification for
this style of academic demo; be ready to explain it if asked in your viva.
