// api.js — REST client for the Flask backend. Same endpoints the Flutter
// app uses (see backend/app.py) — no backend changes were needed to
// support the web client.

// Empty string = same origin as the page. Since the Flask backend now
// serves this frontend too (see backend/app.py), this works unchanged
// whether you're running locally or on the deployed site.
const DEFAULT_BASE_URL = '';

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
      // Not JSON — usually an HTML error page from Flask. Don't dump it on the user.
      if (/^\s*</.test(message)) {
        message =
          response.status === 404 || response.status === 405
            ? 'The server doesn\'t recognise this request — it is probably running an older version. Stop it (Ctrl+C) and run "python app.py" again.'
            : `Server error (${response.status}). Check the terminal running app.py for details.`;
      }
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
  async registerAccount(username, password, address, publicKey, keyBackup) {
    const res = await fetch(`${this.baseUrl}/api/auth/register`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ username, password, address, public_key: publicKey, key_backup: keyBackup }),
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

  async saveKeyBackup(username, password, keyBackup) {
    const res = await fetch(`${this.baseUrl}/api/auth/backup`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ username, password, key_backup: keyBackup }),
    });
    return this._handle(res);
  }

  /** Starts downloading + verifying a document in the background. Spends no view. */
  async prepareDocument(docId, requester) {
    const res = await fetch(`${this.baseUrl}/api/prepare`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ doc_id: docId, requester }),
    });
    return this._handle(res);
  }

  /** Audit trail for one document: share transaction + every recorded open. */
  async getHistory(docId) {
    return this._fetchJson(`${this.baseUrl}/api/history/${docId}`);
  }

  /** Public chain info (network name, block explorer, contract address). */
  async getConfig() {
    return this._fetchJson(`${this.baseUrl}/api/config`);
  }

  async changePassword(username, oldPassword, newPassword, keyBackup) {
    const res = await fetch(`${this.baseUrl}/api/auth/change_password`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ username, old_password: oldPassword, new_password: newPassword, key_backup: keyBackup }),
    });
    return this._handle(res);
  }

  async getSent(address) {
    const data = await this._fetchJson(`${this.baseUrl}/api/sent/${address}`);
    return data.documents;
  }

  /** fetch with a timeout, so a slow blockchain node shows an error instead of loading forever. */
  async _fetchJson(url, ms = 45000) {
    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), ms);
    try {
      return await this._handle(await fetch(url, { signal: ctrl.signal }));
    } catch (e) {
      if (e.name === 'AbortError') throw new Error('The server took too long to respond (the blockchain node may be slow). Try again.');
      throw e;
    } finally {
      clearTimeout(timer);
    }
  }

  /** Resolves a username to { username, address, public_key }. */
  async getUser(username) {
    const res = await fetch(`${this.baseUrl}/api/user/${encodeURIComponent(username)}`);
    return this._handle(res);
  }

  /** New-device login: keeps the same permanent address, swaps the public key. */
  async rekey(username, password, publicKey) {
    const res = await fetch(`${this.baseUrl}/api/auth/rekey`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ username, password, public_key: publicKey }),
    });
    return this._handle(res);
  }

  async getPublicKey(address) {
    const res = await fetch(`${this.baseUrl}/api/public_key/${address}`);
    const data = await this._handle(res);
    return data.public_key;
  }

  async uploadDocument({ ciphertext, wrappedKey, sender, receiver, viewLimit, filename, allowDownload = false, expiresIn = 0 }) {
    const form = new FormData();
    form.append('sender', sender);
    form.append('receiver', receiver);
    form.append('view_limit', String(viewLimit));
    form.append('expires_in', String(expiresIn));
    form.append('allow_download', allowDownload ? 'true' : 'false');
    form.append('wrapped_key', wrappedKeyToBase64(wrappedKey));
    form.append('ciphertext', new Blob([ciphertext]), filename || 'document.enc');

    const res = await fetch(`${this.baseUrl}/api/upload`, { method: 'POST', body: form });
    return this._handle(res);
  }

  async getInbox(address) {
    const data = await this._fetchJson(`${this.baseUrl}/api/inbox/${address}`);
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

  /** Right to erasure: sender unpins the encrypted file from IPFS. On-chain record stays. */
  async eraseDocument(docId, requester) {
    const res = await fetch(`${this.baseUrl}/api/erase`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ doc_id: docId, requester }),
    });
    return this._handle(res);
  }

  /** Receiver removes a document from their own inbox (on-chain record and sender's copy untouched). */
  async deleteFromInbox(docId, requester) {
    const res = await fetch(`${this.baseUrl}/api/inbox/delete`, {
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
