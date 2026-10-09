# SafeDox

Encrypted, view-limited document sharing. Files are encrypted on the sender's device, stored on IPFS, and the
view limit / revocation is enforced by a smart contract.

| Part | Folder | What it is |
|---|---|---|
| Backend + web app | `backend/`, `web/` | Flask API that also serves the web app (an installable PWA) |
| Android app | `app/` | Flutter app; same accounts, keys and encryption as the web app |
| Smart contract | `contracts/` | `SafeDox.sol` and deployment notes |

**Deploying and publishing the app: read [`DEPLOY.md`](DEPLOY.md).**
Once deployed, `https://YOUR-APP.onrender.com/download` is the page you share: Android users get the APK,
everyone else gets the installable web app.
