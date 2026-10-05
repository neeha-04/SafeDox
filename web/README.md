# SafeDox web client

Plain HTML/CSS/JavaScript (ES modules), no build step. Flask serves this folder, so run the backend and open
`http://localhost:5000`. It is also an installable PWA (`manifest.webmanifest`, `sw.js`).

| File | Role |
|---|---|
| `index.html`, `style.css` | App shell, design system, light/dark themes |
| `app.js` | UI logic: auth, Home, My Documents, Share, Sent, Settings, viewer, feature switches |
| `crypto.js` | On-device encryption (Web Crypto): AES-256-GCM, ECDH P-256, key backup |
| `api.js` | REST client for the Flask backend |
| `storage.js` | Keeps the identity (private key) in the browser's IndexedDB |
| `about.js` | The "How it works" (Learn) page |
| `icons.js`, `pwa.js`, `sw.js` | Icons, install prompt/offline bar, service worker (never caches `/api`) |
| `vendor/`, `fonts/` | Bundled PDF viewer (pdf.js), Word renderer (mammoth), fonts: no CDN needed |

Switches at the top of `app.js`: `FEATURES` (expiry, notifications, inbox search, welcome tour, change password)
and `FEATURE_KEY_BACKUP`.

Viewer protections (deterrents, not guarantees): in-page rendering on canvas, no download unless the sender
allowed it, blocked right-click/copy/save/print shortcuts, username watermark. No browser can stop screenshots.

Crypto differences from the Flutter app are listed in the root `README.md`; documents encrypted by this client
cannot be opened by the Flutter client and vice versa.
