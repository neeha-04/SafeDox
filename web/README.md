# SafeDox Web

A browser-based client for SafeDox — no Android SDK, no app store, just a
webpage. Later you can point a QR code or short link at wherever this ends
up hosted.

## What's here

```
web/
  index.html    — page structure (Inbox tab + Send tab)
  style.css     — visual design (ink-navy + brass "vault" theme)
  crypto.js     — on-device encryption (Web Crypto API)
  storage.js    — persists your identity in this browser (IndexedDB)
  api.js        — talks to the Flask backend
  app.js        — wires it all together
```

No backend changes were needed — this calls the exact same
`/api/register`, `/api/upload`, `/api/inbox/<address>`, `/api/access`,
`/api/revoke` endpoints the Flutter app uses.

## Run it

You need two things running at once, in two terminals:

**Terminal 1 — the backend** (if not already running):
```bash
cd backend
python3 app.py
```

**Terminal 2 — the web app.** Browsers block ES module imports (`import
... from`) over a plain `file://` URL, so this needs a tiny local server —
you don't need to install anything extra, Python already has one built in:
```bash
cd web
python3 -m http.server 8080
```
Then open **http://localhost:8080** in your browser.

That's it — no `npm install`, no build step. Open the same URL in a second
browser (or an incognito window) to simulate a second user and test
sending a document between two identities.

## What's actually been verified

- ✅ **`crypto.js`'s core logic — actually run and tested**, not just
  written: encrypt→wrap→unwrap→decrypt round-trip works, a corrupted
  ciphertext is correctly rejected, and a wrong private key is correctly
  rejected. See the self-test output from development — you can reproduce
  it yourself with Node (v19+, any version with global Web Crypto):
  ```bash
  node --input-type=module -e "
  import('./crypto.js').then(async (c) => {
    const a = await c.generateIdentityKeyPair();
    const key = c.generateAesKeyBytes();
    const wrapped = await c.wrapAesKey(key, a.publicKeyHex);
    const back = await c.unwrapAesKey(wrapped, a.privateKeyJwk);
    console.log('keys match:', Buffer.from(key).equals(Buffer.from(back)));
  });"
  ```
- ⚠️ **The full UI (`index.html`/`app.js`) has NOT been opened in an
  actual browser** in this sandbox (no GUI browser available here). The
  logic is straightforward DOM manipulation and should work, but you are
  the first person to actually click these buttons — budget time to catch
  any rough edges.

## Known limitations (by design, not bugs)

- **Not compatible with the Flutter app's encryption.** The web client
  uses ECDH on curve P-256 (all browsers support this natively via Web
  Crypto); the Flutter app uses secp256k1. A document encrypted by one
  cannot currently be decrypted by the other. For now, use one client or
  the other consistently — pick web only, or mobile only, until/unless you
  want to invest time in a shared wire format.
- **Private key lives in browser storage (IndexedDB), not a hardware
  keychain.** A native app can use the phone's secure enclave; a website
  can't. Anyone with access to this browser profile (or its dev tools)
  could read the key. Fine for a demo; worth calling out explicitly in
  your project write-up as a trade-off of the web deployment.
- **"Addresses" are random, not derived from a wallet.** Since nothing
  here needs to hold real funds (the backend's relayer wallet pays all
  gas), each browser identity just generates a random 20-byte hex string
  formatted as an address. The smart contract only checks that it's
  well-formed, not where it came from.
- **No file preview** — documents are offered as a download after
  decryption rather than rendered inline. Wire in a PDF.js viewer or an
  `<img>` tag for image types if you want in-page preview.

## Next step: QR code / shareable link

Once you deploy this somewhere with a real URL (Render, Vercel, GitHub
Pages for the static frontend + any host for the Flask backend, etc.),
generating a QR code for it is simple — any QR generator (e.g.
`qrcode` npm package, or a free web tool) pointed at your deployed URL
will do. Happy to help wire that up once you've picked a host.
