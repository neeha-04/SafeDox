# SafeDox as an installable app

SafeDox's web client is a **Progressive Web App (PWA)**. Once it is served over
HTTPS (or `localhost`), browsers offer to install it: its own icon, full-screen
window, no browser bars, and the interface opens offline.

## What's already built in
- `manifest.webmanifest` — name, colours, icons (incl. maskable), shortcuts (Send / Inbox)
- `sw.js` — service worker: app shell works offline; `/api/*` is **never** cached
- `icons/` — 192 / 512 / maskable / Apple touch icon
- `vendor/` + `fonts/` — PDF viewer, Word renderer and fonts are bundled, so the app has no CDN dependency
- Bottom tab bar on phones, safe-area padding for notches, light/dark/system theme

## Install it (users)
- **Chrome / Edge (desktop & Android):** the Install button appears in Settings and on Home (or use the browser menu → *Install app*).
- **iPhone / iPad (Safari):** Share → *Add to Home Screen*.

## Deploy (Render, as in render.yaml)
1. Push the repo; create a Render **Web Service** from it (`render.yaml` / `Procfile` already point at gunicorn).
2. Set the same environment variables you use locally in `backend/.env` (RPC URL, contract address, private key, Pinata keys) in Render's dashboard — **never commit `.env`**.
3. HTTPS is automatic on Render. It is **required**: the browser's encryption API and the service worker only work on `https://` or `localhost`.
4. Open the Render URL in Chrome → install.

## Before you call it production
These are real gaps, listed so you can plan them:
1. **API authentication.** Login proves a password, but later API calls (inbox, access, sent, revoke) identify the user only by their address. Add session tokens (e.g. signed JWT in an HttpOnly cookie) and check them on every route.
2. **Database persistence.** SQLite on Render's free tier is wiped on redeploy. Use a persistent disk or move to Postgres.
3. **Rate limiting** on login/register/lookup (e.g. Flask-Limiter) to slow guessing and username scraping.
4. **Key recovery.** Keys live in the browser; the optional key backup is built but switched off (`FEATURE_KEY_BACKUP` in `web/app.js`).
5. **Sepolia → mainnet/L2** and gas funding for the server wallet that relays transactions.
6. Replace Pinata free-tier limits / add pinning redundancy if documents must live long-term.

## Getting into app stores (optional, later)
- **Android (Play Store):** wrap the deployed HTTPS URL with a Trusted Web Activity — PWABuilder.com generates the package from your manifest.
- **iOS / Android native shells:** Capacitor (`npx cap init`) can wrap `web/` directly.
- **Windows (Microsoft Store):** PWABuilder also generates an MSIX.
