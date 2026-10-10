# Deploy SafeDox (Render) and publish the Android app

Result: people open `https://YOUR-APP.onrender.com/download` on a phone or laptop and get the Android app (APK)
or the installable web app. Everything below is one-time setup.

## 0. Before you start
- **Rotate your keys if the old zip was shared with anyone.** `backend/.env` (Pinata, RPC, relayer private key)
  was inside it. This package leaves `.env` out on purpose; enter the values in Render instead (step 2).
- Put this folder in a GitHub repository (branch `main`). `backend/.env` is git-ignored — keep it that way.
- **Commit everything before pushing.** `app/`, `.github/`, `web/download.html` and this file are new — run
  `git add -A && git commit -m "SafeDox app" && git push` and check they show up on GitHub (the Actions tab must list *Build Android APK*).

## 1. Database (important: this is what keeps accounts from disappearing)
Render's free web service has no permanent disk, so the old SQLite file was wiped on every restart and **all accounts
vanished**. SafeDox now stores everything in an external **Postgres** database when `DATABASE_URL` is set.
1. Create a free Postgres database at https://neon.tech (or Supabase). Copy its connection string
   (looks like `postgresql://user:pass@host/dbname?sslmode=require`).
2. In Render → your service → **Environment** → add `DATABASE_URL` = that string → Save (it redeploys).
3. Check `https://YOUR-APP.onrender.com/api/health`: it should say `"database": "postgres"`.
Register once after this; from then on accounts and files stay, no matter how often Render restarts.
(Avoid Render's own free Postgres: it is deleted after 30 days.)

## 2. Create the Render service
1. Render dashboard → **New → Blueprint** → pick your repo (it reads `render.yaml`).
2. When asked, fill in the secret values: `PINATA_JWT`, `SEPOLIA_RPC_URL`, `CONTRACT_ADDRESS`, `RELAYER_PRIVATE_KEY`
   (and optionally `IPFS_GATEWAY`).
3. Deploy. Open `https://YOUR-APP.onrender.com/api/health` — it should show `"status": "ok"`.

`render.yaml` also sets `--timeout 180` for gunicorn. This matters: sharing or opening a document writes to the
blockchain and can take longer than gunicorn's default 30 seconds, which would kill the request mid-transaction.

## 3. Build the Android app (GitHub Actions)
1. GitHub repo → **Settings → Secrets and variables → Actions → Variables → New repository variable**
   `SAFEDOX_SERVER` = `https://YOUR-APP.onrender.com` (no trailing slash).
2. Repo → **Settings → Actions → General → Workflow permissions → Read and write permissions**.
3. Repo → **Actions → Build Android APK → Run workflow**.
4. The workflow analyses the code, runs the crypto tests, builds the APK and commits it to
   `backend/downloads/SafeDox.apk`. Render sees the commit and redeploys (~2 minutes).
5. Open `https://YOUR-APP.onrender.com/download` — the Android download button is live.

**If the workflow fails**, open the failed step and send me the red error text. This is the first time the Flutter
code is compiled, so a small fix is possible; it is usually a one-line change.

Later changes to anything under `app/` rebuild the APK automatically.

## 4. What each device gets
| Device | Experience |
|---|---|
| Android phone | `/download` → **Download for Android** → install the APK (allow "Install unknown apps" once) |
| iPhone / iPad | `/download` → Safari **Share → Add to Home Screen** (installable web app). iOS cannot install apps from a link; a real iOS app needs an Apple Developer account and TestFlight/App Store. |
| Laptop | `/` is the full web app; Chrome/Edge offer **Install**. `/download` shows a **QR code** — scan it with a phone to get the app. |

The APK is signed with Flutter's debug key, so Android may show an "unknown developer" notice. That's normal for
apps installed outside the Play Store. Publishing on the Play Store needs your own signing key and a $25 developer account.

## 4b. Why the web version is not a Flutter web build
The browser version (`web/`) uses the browser's built-in WebCrypto, so the 310,000-round password hashing that
protects your key takes a fraction of a second. A Flutter web build would run that in Dart on the page's main thread
and freeze the screen for many seconds on every login. The browser app and the Android app are the same product
(same accounts, same encryption, same look); each uses the technology that is fastest on its platform.

## 5. About Apify
Apify is built for scrapers/Actors, not for hosting a long-running Flask API with a database, so I did not set it
up. Render (above) is the right host for this project.

## 6. Quick checklist when something misbehaves
- First request after idle is slow → the server was asleep; the app shows a "waking up" message and retries work.
- "Server error" on share/open → check Render logs; usually Sepolia RPC limits, an unfunded relayer wallet, or a Pinata limit.
- Login on phone says "No key backup" → the account was created before backups existed; the app offers to create a new key
  (old documents locked to the previous key cannot be opened).
- Phone says "different key" → the document was shared before you re-keyed; ask the sender to send it again.
