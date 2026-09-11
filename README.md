# SafeDox

A secure mobile document-sharing app using client-side AES-256+ECC
encryption, IPFS/Pinata decentralized storage, and an Ethereum (Sepolia)
smart contract that enforces view-count access limits. Built for VTU
BIC685.

> **Where this stands:** your uploaded `SafeDox-main.zip` contained only
> empty folders — no code existed yet. Everything in this repo was built
> from scratch based on your `SafeDox_Project_Documentation.pdf`. See the
> **Status** section below for exactly what's verified working vs. what
> you still need to test with real credentials.

## Layout

```
contracts/   Solidity smart contract (compiles clean — see contracts/DEPLOY.md)
backend/     Flask coordinator: encryption reference impl, IPFS, blockchain glue
mobile/      Flutter app: on-device encryption, inbox, send/receive flows
```

## Quick start

1. **Smart contract**: follow `contracts/DEPLOY.md` to deploy `SafeDox.sol`
   to Sepolia via Remix + MetaMask. You'll come away with a contract
   address and a relayer private key.
2. **Backend**: follow `backend/README.md` — fill in `.env`, run
   `python3 app.py`.
3. **Mobile app**: follow `mobile/README.md` — scaffold platform folders
   with `flutter create`, `flutter pub get`, point it at your backend, run.

Do them in that order — the backend needs a deployed contract to be
useful, and the mobile app needs a running backend.

## Status — what's actually been verified

| Layer | Status |
|---|---|
| `contracts/SafeDox.sol` | ✅ Compiles cleanly with solc 0.8.19 (ran in this sandbox). ABI generated at `contracts/SafeDox_ABI.json`. Not yet deployed/tested on live Sepolia. |
| `backend/encryption.py` | ✅ Full self-test passes: encrypt→decrypt round-trip, tamper detection (HMAC), wrong-key rejection. Run `python3 encryption.py` to see it yourself. |
| `backend/app.py` (Flask routes) | ✅ Smoke-tested with Flask's test client — all routes respond correctly and fail cleanly (no crashes) when Pinata/chain aren't configured. Not yet tested against live Pinata/Sepolia. |
| `backend/blockchain_service.py` | ⚠️ Written against current Web3.py v8 APIs, but never run against a live RPC connection (no funded wallet/RPC available in this sandbox). |
| `backend/ipfs_service.py` | ⚠️ Written against Pinata's documented REST API, never run against a live Pinata account. |
| `mobile/` (Flutter/Dart) | ⚠️ **Not compiled or run at all** — no Flutter SDK or pub.dev access in this sandbox. Written carefully against standard `pointycastle`/`cryptography`/`web3dart` API patterns, but you MUST run `flutter pub get` / `flutter analyze` / `flutter run` and fix whatever comes up before relying on it. |

**Bottom line:** the cryptography core and the smart contract are the
parts I could actually prove work, and they do. The IPFS/blockchain
plumbing and the entire mobile app are solid first drafts that need your
own end-to-end testing with real Sepolia/Pinata credentials and a real
Flutter toolchain — I don't have access to either in this environment.

## Suggested next steps for you

1. Deploy the contract (`contracts/DEPLOY.md`) — 15 minutes.
2. Get the backend talking to it — run the one-liner test in
   `backend/README.md`.
3. `flutter create` the mobile scaffolding and get `flutter pub get` to
   succeed — this is the step most likely to need small fixes on your end,
   since I couldn't verify package versions/APIs against a real SDK.
4. Do one full manual round trip: register two identities, send a document
   between them, view it, confirm the view count decrements, confirm it
   locks out after the limit, and — for your evaluation criteria — try
   deliberately corrupting a file on IPFS (or swap the on-chain CID) to
   confirm tamper detection actually blocks access.

If anything breaks along the way, come back with the exact error message
and I'll help you fix it.
