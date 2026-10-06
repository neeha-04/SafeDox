// storage.js — persists the browser's SafeDox identity across page reloads.
//
// Uses IndexedDB rather than localStorage: it survives longer (not cleared
// under Safari's 7-day ITP cap the same way), and stores structured data
// (the private key JWK) without manual JSON stringify bookkeeping.
//
// Security note: a plain website has no hardware keychain to fall back on
// the way a native app does — the private key necessarily lives in this
// browser profile's storage. That's an inherent trade-off of the "just a
// website" deployment, not a bug. Document this clearly for your write-up:
// anyone with access to this browser profile (or its dev tools) can read
// the key. Treat this as suitable for a demo/prototype, and revisit if
// SafeDox ever needs to defend against a shared/public computer.

const DB_NAME = 'safedox';
const DB_VERSION = 2;
const STORE_NAME = 'identity';
const RECORD_KEY = 'current';

function openDb() {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open(DB_NAME, DB_VERSION);
    request.onupgradeneeded = () => {
      const db = request.result;
      if (!db.objectStoreNames.contains(STORE_NAME)) db.createObjectStore(STORE_NAME);
      if (!db.objectStoreNames.contains('downloads')) db.createObjectStore('downloads', { keyPath: 'key' });
    };
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
}

export async function saveIdentity({ address, publicKeyHex, privateKeyJwk, username }) {
  const db = await openDb();
  return new Promise((resolve, reject) => {
    const tx = db.transaction(STORE_NAME, 'readwrite');
    tx.objectStore(STORE_NAME).put({ address, publicKeyHex, privateKeyJwk, username }, RECORD_KEY);
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error);
  });
}

export async function loadIdentity() {
  const db = await openDb();
  return new Promise((resolve, reject) => {
    const tx = db.transaction(STORE_NAME, 'readonly');
    const request = tx.objectStore(STORE_NAME).get(RECORD_KEY);
    request.onsuccess = () => resolve(request.result || null);
    request.onerror = () => reject(request.error);
  });
}

export async function clearIdentity() {
  const db = await openDb();
  return new Promise((resolve, reject) => {
    const tx = db.transaction(STORE_NAME, 'readwrite');
    tx.objectStore(STORE_NAME).delete(RECORD_KEY);
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error);
  });
}

// ---- offline copies ("Downloads" tab): encrypted file + wrapped key, kept only in this browser ----
async function dlTx(mode, fn) {
  const db = await openDb();
  return new Promise((resolve, reject) => {
    const tx = db.transaction('downloads', mode);
    const r = fn(tx.objectStore('downloads'));
    tx.oncomplete = () => resolve(r && r.result);
    tx.onerror = () => reject(tx.error);
  });
}
export const saveDownload = (rec) => dlTx('readwrite', (s) => s.put(rec));
export const deleteDownload = (key) => dlTx('readwrite', (s) => s.delete(key));
export const getDownload = (key) => dlTx('readonly', (s) => s.get(key));
export async function listDownloads(owner) {
  return ((await dlTx('readonly', (s) => s.getAll())) || []).filter((r) => r.owner === owner);
}
