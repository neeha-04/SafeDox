// api.js — REST client for the Flask backend. Same endpoints the Flutter
// app uses (see backend/app.py) — no backend changes were needed to
// support the web client.

const DEFAULT_BASE_URL = 'http://localhost:5000';

export class ApiError extends Error {
  constructor(message, statusCode) {
    super(message);
    this.statusCode = statusCode;
  }
}

export class Api {
  constructor(baseUrl = DEFAULT_BASE_URL) {
    this.baseUrl = baseUrl;
  }

  async _handle(response) {
    if (response.ok) return response.json();
    let message = await response.text();
    try {
      const decoded = JSON.parse(message);
      if (decoded.error) message = decoded.error;
    } catch (_) {
      /* not JSON, keep raw text */
    }
    throw new ApiError(message, response.status);
  }

  async registerPublicKey(address, publicKey) {
    const res = await fetch(`${this.baseUrl}/api/register`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ address, public_key: publicKey }),
    });
    return this._handle(res);
  }

  /** Creates a username/password account bound to an address+public key
   * that was already generated client-side (see crypto.js). */
  async registerAccount(username, password, address, publicKey) {
    const res = await fetch(`${this.baseUrl}/api/auth/register`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ username, password, address, public_key: publicKey }),
    });
    return this._handle(res);
  }

  /** Verifies username/password. Returns { address, public_key } on success.
   * Does NOT return a private key — see database.py's docstring. */
  async login(username, password) {
    const res = await fetch(`${this.baseUrl}/api/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ username, password }),
    });
    return this._handle(res);
  }

  async getPublicKey(address) {
    const res = await fetch(`${this.baseUrl}/api/public_key/${address}`);
    const data = await this._handle(res);
    return data.public_key;
  }

  async uploadDocument({ ciphertext, wrappedKey, sender, receiver, viewLimit, filename }) {
    const form = new FormData();
    form.append('sender', sender);
    form.append('receiver', receiver);
    form.append('view_limit', String(viewLimit));
    form.append('wrapped_key', wrappedKeyToBase64(wrappedKey));
    form.append('ciphertext', new Blob([ciphertext]), filename || 'document.enc');

    const res = await fetch(`${this.baseUrl}/api/upload`, { method: 'POST', body: form });
    return this._handle(res);
  }

  async getInbox(address) {
    const res = await fetch(`${this.baseUrl}/api/inbox/${address}`);
    const data = await this._handle(res);
    return data.documents;
  }

  async accessDocument(docId, requester) {
    const res = await fetch(`${this.baseUrl}/api/access`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ doc_id: docId, requester }),
    });
    return this._handle(res);
  }

  async revokeDocument(docId, requester) {
    const res = await fetch(`${this.baseUrl}/api/revoke`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ doc_id: docId, requester }),
    });
    return this._handle(res);
  }
}

function wrappedKeyToBase64(bytes) {
  let binary = '';
  for (let i = 0; i < bytes.length; i++) binary += String.fromCharCode(bytes[i]);
  return btoa(binary);
}
