# SafeDox: go-live checklist (about 20 minutes)

What people get when they open your Render link `https://YOUR-APP.onrender.com`:

| Visitor | What happens |
|---|---|
| Laptop | Full web app. The sign-in screen has a **Get the Android app** link; `/download` shows a QR code to scan with a phone. |
| Android phone | `/download` → **Download for Android** → install the APK (the real Flutter app). |
| iPhone | `/download` → Safari **Share → Add to Home Screen** (iOS cannot install an app from a link; a real iOS app needs an Apple Developer account). |

## Do these in order
1. **Push this folder to GitHub (branch `main`).** If your repo still has the old `lib/`, `mobile/` and root `pubspec.yaml`, remove them first:
   `git rm -r lib mobile pubspec.yaml`
2. **Render → New → Blueprint** → pick the repo. Fill in the four secret values when asked
   (`PINATA_JWT`, `SEPOLIA_RPC_URL`, `CONTRACT_ADDRESS`, `RELAYER_PRIVATE_KEY`). Type them in Render only, never in a chat or a commit.
   Check `https://YOUR-APP.onrender.com/api/health` shows `"status": "ok"`.
3. **GitHub → Settings → Secrets and variables → Actions → Variables**: add `SAFEDOX_SERVER` = your Render URL (https, no trailing slash).
4. **GitHub → Settings → Actions → General → Workflow permissions → Read and write.**
5. **GitHub → Actions → Build Android APK → Run workflow.** About 10 minutes. It analyses the code, runs the crypto tests, builds the APK and commits it to `backend/downloads/SafeDox.apk`. Render then redeploys by itself.
6. Open `https://YOUR-APP.onrender.com/download` on a phone and on a laptop and confirm the download works.

## Things that will bite you if skipped
- **Render plan.** Accounts live in a SQLite file. Render's free plan has no persistent disk, so every restart deletes all accounts. `render.yaml` uses the `starter` plan with a 1 GB disk (about $7/month) for this reason.
- **First load after idle is slow** on small plans. The app shows a "waking up" message and retries.
- **Relayer wallet needs Sepolia ETH.** If sharing or opening fails with a server error, check Render logs: it is almost always the RPC limit or an empty relayer wallet.
- **Apify** is built for scrapers and Actors, not a long-running Flask server with a database. Use Render.

## What was and wasn't tested
Tested here: backend dependencies install cleanly; the server boots the way Render starts it; the web app, `/download`, QR code, manifest, service worker, health, register and login all respond correctly; the Flutter app's encryption test vectors decrypt correctly under the web app's exact scheme (independent Python check).
**Not tested:** compiling the Flutter app. The Flutter SDK cannot be downloaded in the environment this was prepared in, so step 5 is the first real compile. If a step in the workflow turns red, copy the red error text; it is usually a one-line fix.
