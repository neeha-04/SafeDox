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
web/         Browser client — no Android SDK needed, just a webpage (see web/README.md)
mobile/      Flutter app: on-hold for now while going the web route first
```

## Quick start (web-first path)

1. **Smart contract**: follow `contracts/DEPLOY.md` to deploy `SafeDox.sol`
   to Sepolia via Remix + MetaMask. You'll come away with a contract
   address and a relayer private key. *(You've likely already done this.)*
2. **Backend**: follow `backend/README.md` — fill in `.env`, run
   `python3 app.py`.
3. **Web app**: follow `web/README.md` — run a local static server, open
   it in two browser windows to simulate sender + receiver, and try a
   real send/view round trip.

The Flutter app in `mobile/` still exists and can be picked back up later
— it talks to the exact same backend, no changes needed there. It just
needs the Android SDK (or `flutter run -d chrome`, which reuses this same
web/ approach conceptually) to actually run.

## Status — what's actually been verified

| Layer | Status |
|---|---|
| `contracts/SafeDox.sol` | ✅ Compiles cleanly with solc 0.8.19 (ran in this sandbox). ABI generated at `contracts/SafeDox_ABI.json`. Not yet deployed/tested on live Sepolia. |
| `backend/encryption.py` | ✅ Full self-test passes: encrypt→decrypt round-trip, tamper detection (HMAC), wrong-key rejection. Run `python3 encryption.py` to see it yourself. |
| `backend/app.py` (Flask routes) | ✅ Smoke-tested with Flask's test client — all routes respond correctly and fail cleanly (no crashes) when Pinata/chain aren't configured. Not yet tested against live Pinata/Sepolia. |
| `backend/blockchain_service.py` | ⚠️ Written against current Web3.py v8 APIs, but never run against a live RPC connection (no funded wallet/RPC available in this sandbox). |
| `backend/ipfs_service.py` | ⚠️ Written against Pinata's documented REST API — **you've likely already confirmed this works live**, based on our conversation. |
| `web/` (browser client) | ✅ **The crypto core (`crypto.js`) was actually run and tested in Node** (same Web Crypto API browsers use) — round-trip, tamper detection, and wrong-key rejection all verified. ⚠️ The UI itself (`index.html`/`app.js`) has not been clicked through in a real browser in this sandbox (no GUI browser available here) — you're the first to actually use it. |
| `mobile/` (Flutter/Dart) | ⚠️ **Not compiled or run at all** — parked for now while you go the web route first; pick it up later if you still want a native app. |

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
