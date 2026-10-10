// app.js — SafeDox web client UI logic.

import * as sdcrypto from './crypto.js';
import * as storage from './storage.js';
import { Api } from './api.js';
import { ico, hydrateIcons } from './icons.js';
import { renderAbout } from './about.js';
import { initPwa, onInstallState, promptInstall } from './pwa.js';
import './installsheet.js';

const api = new Api(); // same origin — see api.js
let identity = null; // { address, publicKeyHex, privateKeyJwk, username }

const $ = (id) => document.getElementById(id);

// ---------------------------------------------------------------------
// Icons (inline SVG, so no extra requests)
// ---------------------------------------------------------------------


// ---------------------------------------------------------------------
// Password fields: show/hide toggle + strength checker
// ---------------------------------------------------------------------

/** Wraps every password input under `root` with an eye button that toggles visibility. */
function enhancePasswordInputs(root = document) {
  root.querySelectorAll('input[type="password"]').forEach((input) => {
    if (input.dataset.pw) return;
    input.dataset.pw = '1';
    const wrap = document.createElement('div');
    wrap.className = 'pw-wrap';
    input.parentNode.insertBefore(wrap, input);
    wrap.appendChild(input);
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'pw-toggle';
    btn.setAttribute('aria-label', 'Show password');
    btn.innerHTML = ico('eye');
    btn.onclick = () => {
      const show = input.type === 'password';
      input.type = show ? 'text' : 'password';
      btn.innerHTML = ico(show ? 'eyeoff' : 'eye');
      btn.setAttribute('aria-label', show ? 'Hide password' : 'Show password');
      input.focus();
    };
    wrap.appendChild(btn);
  });
}

const COMMON_PASSWORDS = ['password', 'password1', '12345678', '123456789', 'qwerty123', 'qwertyuiop', 'iloveyou', 'admin123', 'welcome1', 'letmein1', 'abc12345', 'password123', '11111111', '00000000'];

/** Returns { level 0-4, label, rules[], ok } for a candidate password. */
function checkPassword(pw, username = '') {
  const rules = [
    { text: '8+ characters', ok: pw.length >= 8 },
    { text: 'Upper & lowercase', ok: /[a-z]/.test(pw) && /[A-Z]/.test(pw) },
    { text: 'A number', ok: /\d/.test(pw) },
    { text: 'A symbol (!@#…)', ok: /[^A-Za-z0-9]/.test(pw) },
  ];
  const lower = pw.toLowerCase();
  const common = COMMON_PASSWORDS.includes(lower) || /^(.)\1+$/.test(pw) || /^(0123|1234|abcd|qwer)/.test(lower);
  const hasName = username.length >= 3 && lower.includes(username.toLowerCase());

  let level = 0;
  if (pw.length >= 8) {
    level = rules.slice(1).filter((r) => r.ok).length + 1; // 1..4
    if (pw.length >= 14) level = Math.min(4, level + 1);
    if (common || hasName) level = 1;
    level = Math.min(level, 4);
  } else if (pw.length > 0) {
    level = 1;
  }
  let label = ['', 'Weak', 'Fair', 'Good', 'Strong'][level];
  if (common && pw.length >= 8) label = 'Weak — too common';
  else if (hasName && pw.length >= 8) label = 'Weak — contains your username';
  return { level, label, rules, ok: pw.length >= 8 && level >= 2 && !common && !hasName, common, hasName };
}

/** Renders the strength meter into #<prefix>-strength / -label / -rules. */
function renderStrength(prefix, pw, username = '') {
  const box = $(`${prefix}-strength`);
  if (!pw) { box.hidden = true; return; }
  const r = checkPassword(pw, username);
  box.hidden = false;
  box.dataset.level = r.level;
  $(`${prefix}-label`).textContent = r.label;
  $(`${prefix}-rules`).innerHTML = r.rules.map((x) => `<li class="${x.ok ? 'ok' : ''}">${x.text}</li>`).join('');
}

function updateStrengthMeter() {
  renderStrength('pw', $('register-password').value, $('register-username').value.trim());
}

// ---------------------------------------------------------------------
// Small helpers
// ---------------------------------------------------------------------

function escapeHtml(str) {
  const div = document.createElement('div');
  div.textContent = str ?? '';
  return div.innerHTML;
}

function shorten(address) {
  return `${address.slice(0, 6)}…${address.slice(-4)}`;
}

function toast(message) {
  const el = document.createElement('div');
  el.className = 'toast';
  el.textContent = message;
  $('toasts').appendChild(el);
  setTimeout(() => el.remove(), 2400);
}

function timeAgo(unixSeconds) {
  const diff = Math.max(0, Date.now() / 1000 - Number(unixSeconds));
  if (diff < 60) return 'just now';
  if (diff < 3600) return `${Math.floor(diff / 60)} min ago`;
  if (diff < 86400) return `${Math.floor(diff / 3600)} h ago`;
  if (diff < 86400 * 30) return `${Math.floor(diff / 86400)} d ago`;
  return new Date(Number(unixSeconds) * 1000).toLocaleDateString();
}

function timeUntil(unixSeconds) {
  const diff = Number(unixSeconds) - Date.now() / 1000;
  if (diff < 3600) return `in ${Math.max(1, Math.floor(diff / 60))} min`;
  if (diff < 86400) return `in ${Math.floor(diff / 3600)} h`;
  return `in ${Math.floor(diff / 86400)} d`;
}

function formatSize(bytes) {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / 1024 / 1024).toFixed(1)} MB`;
}

const status = {
  info: (m) => `<div class="status-card info"><div class="spinner"></div><div>${m}</div></div>`,
  error: (m) => `<div class="status-card error">${ico('alert')}<div>${escapeHtml(m)}</div></div>`,
  ok: (m) => `<div class="status-card ok">${ico('check')}<div>${m}</div></div>`,
};

// ---------------------------------------------------------------------
// File type helpers
// ---------------------------------------------------------------------

const TEXT_EXT = ['txt', 'md', 'csv', 'tsv', 'json', 'log', 'xml', 'yml', 'yaml', 'ini'];
const IMAGE_EXT = ['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'];

function extOf(filename) {
  const m = /\.([A-Za-z0-9]+)$/.exec(filename || '');
  return m ? m[1].toLowerCase() : '';
}

/** What the in-page viewer can render: 'pdf' | 'image' | 'text' | 'docx' | null */
function viewKind(filename) {
  const e = extOf(filename);
  if (e === 'pdf') return 'pdf';
  if (e === 'docx') return 'docx';
  if (IMAGE_EXT.includes(e)) return 'image';
  if (TEXT_EXT.includes(e)) return 'text';
  return null;
}

function fileIconHtml(filename) {
  const e = extOf(filename);
  const cls = e === 'pdf' ? 'pdf' : IMAGE_EXT.includes(e) ? 'img' : e === 'docx' ? 'doc' : 'txt';
  return `<span class="fi-file ${cls}">${escapeHtml(e || 'file')}</span>`;
}

// ---------------------------------------------------------------------
// Theme (light / dark) — initial value is set in index.html's <head>
// script so there's no flash; this just handles the toggle.
// ---------------------------------------------------------------------

const getThemePref = () => { try { return localStorage.getItem('safedox-theme-pref') || 'system'; } catch (_) { return 'system'; } };
const effectiveTheme = (pref) => (pref === 'system' ? (matchMedia('(prefers-color-scheme: light)').matches ? 'light' : 'dark') : pref);

function applyTheme(pref) {
  const t = effectiveTheme(pref);
  document.documentElement.dataset.theme = t;
  document.documentElement.dataset.themePref = pref;
  try { localStorage.setItem('safedox-theme-pref', pref); } catch (_) { /* private mode */ }
  document.querySelector('meta[name=theme-color]')?.setAttribute('content', t === 'light' ? '#f6f7fd' : '#070b14');
  document.querySelectorAll('#theme-pref .seg-opt').forEach((b) => b.classList.toggle('active', b.dataset.pref === pref));
}

document.querySelectorAll('[data-theme-toggle]').forEach((btn) =>
  btn.addEventListener('click', () => applyTheme(document.documentElement.dataset.theme === 'light' ? 'dark' : 'light')),
);
document.querySelectorAll('#theme-pref .seg-opt').forEach((b) => b.addEventListener('click', () => applyTheme(b.dataset.pref)));
matchMedia('(prefers-color-scheme: light)').addEventListener('change', () => getThemePref() === 'system' && applyTheme('system'));

// ---------------------------------------------------------------------
// Bootstrap
// ---------------------------------------------------------------------

// Key backup keeps your encryption key recoverable (encrypted with your password) so you
// can log in on any device/browser and still open your documents. Set false to disable the banner,
// the "Back up my key" menu item, and automatic backups at sign-up/login.
const FEATURE_KEY_BACKUP = true;

// Features that are NOT in the SafeDox project documents (synopsis / documentation).
// They are built but switched off so the app matches the specification exactly.
// The documents deliberately position SafeDox against *time-based* expiry, so
// expiry in particular is off. Flip any to true to bring it back.
const FEATURES = {
  expiry: true,         // time-based expiry (enforced by the Flask server, not on-chain)
  notifications: true,  // polling, "New" pills, inbox badge
  inboxSearch: true,    // search + filter chips in My Documents
  welcomeTour: true,    // first-login tour
  changePassword: true, // Settings > Change password
};

const EXPECTED_API_VERSION = 9;

/** Warns on screen if the running Flask server is older than this web client. */
async function checkBackendVersion() {
  const banner = $('version-banner');
  banner.hidden = true;
  let version = 0;
  try {
    const res = await fetch('/api/health');
    version = (await res.json()).api_version || 0;
  } catch (_) {
    return; // can't reach server at all — other errors will explain
  }
  $('about-version').textContent = `SafeDox web · API v${version || '?'}`;
  if (version >= EXPECTED_API_VERSION) return;
  banner.innerHTML = `${ico('alert')}<div><b>Your backend is out of date</b> (running v${version}, this page needs v${EXPECTED_API_VERSION}). Some features will fail. Stop every running <code>python app.py</code>, make sure <code>backend/app.py</code> and <code>backend/database.py</code> are the new files, then start it once.</div>`;
  banner.hidden = false;
}

async function bootstrap() {
  hydrateIcons();
  enhancePasswordInputs();
  applyTheme(getThemePref());
  initPwa();
  $('backup-key').hidden = !FEATURE_KEY_BACKUP;
  $('expiry-rule').hidden = !FEATURES.expiry;
  $('cp-card').hidden = !FEATURES.changePassword;
  const existing = await storage.loadIdentity();
  if (existing && existing.username) {
    identity = existing;
    await enterApp();
    localKeyIsCurrent().then((ok) => { if (!ok) showStaleKeyModal(); });
  } else {
    $('auth-gate').hidden = false;
  }
}

// Block-explorer details, so every on-chain fact can be checked publicly.
let chainConfig = { network: 'Ethereum Sepolia Testnet', explorer: 'https://sepolia.etherscan.io', contract_address: null };

function explorerLink(kind, value, label) {
  if (!value) return '—';
  return `<a class="ext-link" href="${chainConfig.explorer}/${kind}/${encodeURIComponent(value)}" target="_blank" rel="noopener noreferrer">${escapeHtml(label || `${value.slice(0, 10)}…${value.slice(-6)}`)} ${ico('link')}</a>`;
}

const TABS = ['home', 'inbox', 'send', 'sent', 'learn', 'settings'];

const _normKey = (k) => String(k || '').toLowerCase().replace(/^0x/, '');

/** True unless the server's public key for this account differs from the key held in this browser.
 *  (Network errors count as "fine" so a hiccup never blocks the app.) */
async function localKeyIsCurrent() {
  try {
    const serverKey = await api.getPublicKey(identity.address);
    return !serverKey || _normKey(serverKey) === _normKey(identity.publicKeyHex);
  } catch (_) {
    return true;
  }
}

function showStaleKeyModal() {
  openModal(`
    <h2>This device has an out-of-date key</h2>
    <p>Your account's encryption key was changed (for example by logging in on another device or browser), so this browser can no longer unlock new documents.</p>
    <p><b>Fix:</b> log out here, then log in again with your password. SafeDox will restore your current key from your backup. Documents locked to a key you no longer hold can't be opened, so ask senders to resend them.</p>
    <div class="modal-actions"><button class="btn primary" id="m-ok">OK</button></div>`);
  $('m-ok').onclick = closeModal;
}

async function enterApp() {
  $('auth-gate').hidden = true;
  $('main-app').hidden = false;

  const initial = identity.username.charAt(0);
  ['user-avatar', 'dd-avatar', 'set-avatar'].forEach((id) => ($(id).textContent = initial));
  $('user-name').textContent = `@${identity.username}`;
  $('dd-name').textContent = `@${identity.username}`;
  $('dd-address').textContent = identity.address;
  $('set-username').textContent = `@${identity.username}`;
  $('set-address').textContent = identity.address;

  api.getConfig().then((c) => { chainConfig = { ...chainConfig, ...c }; }).catch(() => { /* defaults are fine */ });
  const wanted = new URLSearchParams(location.search).get('tab');
  switchTab(TABS.includes(wanted) ? wanted : 'home');
  checkBackendVersion();
  checkBackupBanner();
  startPolling();
  maybeShowWelcome();
}

// ---------------------------------------------------------------------
// Auth gate
// ---------------------------------------------------------------------

document.querySelectorAll('[data-authtab]').forEach((tab) => {
  tab.addEventListener('click', () => {
    document.querySelectorAll('[data-authtab]').forEach((t) => t.classList.remove('active'));
    document.querySelectorAll('#auth-gate .panel').forEach((p) => p.classList.remove('active'));
    tab.classList.add('active');
    $(`authpanel-${tab.dataset.authtab}`).classList.add('active');
  });
});

// Enter key submits the visible form.
['login-username', 'login-password'].forEach((id) =>
  $(id).addEventListener('keydown', (e) => e.key === 'Enter' && $('login-button').click()),
);
['register-username', 'register-password'].forEach((id) =>
  $(id).addEventListener('keydown', (e) => e.key === 'Enter' && $('register-button').click()),
);

$('register-password').addEventListener('input', updateStrengthMeter);
$('register-username').addEventListener('input', updateStrengthMeter);

$('register-button').addEventListener('click', async () => {
  const statusEl = $('register-status');
  const username = $('register-username').value.trim();
  const password = $('register-password').value;
  const button = $('register-button');

  if (!/^[A-Za-z0-9_.-]{3,30}$/.test(username)) {
    statusEl.innerHTML = status.error('Username must be 3–30 characters: letters, numbers, dot, dash or underscore.');
    return;
  }
  const strength = checkPassword(password, username);
  if (!strength.ok) {
    statusEl.innerHTML = status.error(
      password.length < 8
        ? 'Password must be at least 8 characters.'
        : strength.hasName
        ? 'Password can\'t contain your username.'
        : strength.common
        ? 'That password is too common. Pick something harder to guess.'
        : 'Password is too weak. Add upper & lowercase letters, numbers or symbols, or make it longer.',
    );
    return;
  }

  button.disabled = true;
  try {
    statusEl.innerHTML = status.info('Generating your encryption keys on this device…');
    const address = sdcrypto.generateAddress();
    const { publicKeyHex, privateKeyJwk } = await sdcrypto.generateIdentityKeyPair();

    statusEl.innerHTML = status.info('Creating your account…');
    const keyBackup = FEATURE_KEY_BACKUP ? await sdcrypto.encryptKeyBackup(privateKeyJwk, password) : undefined;
    await api.registerAccount(username, password, address, publicKeyHex, keyBackup);

    identity = { address, publicKeyHex, privateKeyJwk, username };
    await storage.saveIdentity(identity);
    statusEl.innerHTML = '';
    await enterApp();
  } catch (e) {
    statusEl.innerHTML = status.error(e.message);
  } finally {
    button.disabled = false;
  }
});

$('login-button').addEventListener('click', async () => {
  const statusEl = $('login-status');
  const username = $('login-username').value.trim();
  const password = $('login-password').value;
  const button = $('login-button');

  if (!username || !password) {
    statusEl.innerHTML = status.error('Enter both a username and password.');
    return;
  }

  button.disabled = true;
  try {
    statusEl.innerHTML = status.info('Checking your credentials…');
    const account = await api.login(username, password);
    const name = account.username || username;

    const existing = await storage.loadIdentity();
    if (existing && existing.address.toLowerCase() === account.address.toLowerCase()
        && (!account.public_key || _normKey(account.public_key) === _normKey(existing.publicKeyHex))) {
      identity = { ...existing, username: name };
      await storage.saveIdentity(identity);
      if (FEATURE_KEY_BACKUP && !account.key_backup) {
        // Older account with no backup yet: create one now (we have the password).
        try {
          await api.saveKeyBackup(name, password, await sdcrypto.encryptKeyBackup(existing.privateKeyJwk, password));
        } catch (_) { /* banner will offer it again */ }
      }
      statusEl.innerHTML = '';
      await enterApp();
      return;
    }

    // New device: restore the SAME key from the password-encrypted backup.
    if (account.key_backup) {
      try {
        statusEl.innerHTML = status.info('Restoring your encryption key…');
        const privateKeyJwk = await sdcrypto.decryptKeyBackup(account.key_backup, password);
        identity = { address: account.address, publicKeyHex: account.public_key, privateKeyJwk, username: name };
        await storage.saveIdentity(identity);
        statusEl.innerHTML = '';
        toast('Welcome back — your key was restored on this device');
        await enterApp();
        return;
      } catch (_) {
        /* fall through to the re-key option below */
      }
    }

    // Correct password, but this browser doesn't hold the private key.
    // The address stays the same (it's permanent); only the key is replaced.
    statusEl.innerHTML = `
      <div class="status-card error">${ico('alert')}<div>
        Password verified, but there's no key backup for this account, so this browser can't
        get your old encryption key. You can set this device up with a new key. Your
        username and address stay the same, but documents sent to your <b>old</b> key can't be
        opened here.
      </div></div>
      <button class="btn secondary block" style="margin-top:12px" id="login-rekey-confirm">Set up this device</button>`;
    $('login-rekey-confirm').onclick = async () => {
      statusEl.innerHTML = status.info('Generating a new key for this device…');
      try {
        const { publicKeyHex, privateKeyJwk } = await sdcrypto.generateIdentityKeyPair();
        await api.rekey(name, password, publicKeyHex);
        identity = { address: account.address, publicKeyHex, privateKeyJwk, username: name };
        await storage.saveIdentity(identity);
        if (FEATURE_KEY_BACKUP) {
          try { await api.saveKeyBackup(name, password, await sdcrypto.encryptKeyBackup(privateKeyJwk, password)); } catch (_) { /* banner will offer it */ }
        }
        statusEl.innerHTML = '';
        await enterApp();
      } catch (e) {
        statusEl.innerHTML = status.error(e.message);
      }
    };
  } catch (e) {
    statusEl.innerHTML = status.error(e.message);
  } finally {
    button.disabled = false;
  }
});

// ---------------------------------------------------------------------
// User menu / logout
// ---------------------------------------------------------------------

$('user-chip').addEventListener('click', (e) => {
  e.stopPropagation();
  $('user-dropdown').hidden = !$('user-dropdown').hidden;
});
document.addEventListener('click', (e) => {
  if (!e.target.closest('.user-menu')) $('user-dropdown').hidden = true;
});
$('copy-username').addEventListener('click', () => {
  navigator.clipboard.writeText(identity.username);
  $('user-dropdown').hidden = true;
  toast(`Copied "${identity.username}" — share it so people can send you documents`);
});

$('logout-button').addEventListener('click', () => {
  $('user-dropdown').hidden = true;
  openModal(`
    <h2>Log out?</h2>
    <p>${FEATURE_KEY_BACKUP
      ? 'This clears the encryption key saved in this browser. If your key is backed up, logging in again restores it. Without a backup, documents already sent to you would become unreadable.'
      : 'This clears the encryption key saved in this browser. Documents already sent to you will become unreadable unless you log back in on this same device.'}</p>
    <div class="modal-actions">
      <button class="btn secondary" id="m-cancel">Stay logged in</button>
      <button class="btn danger" id="m-ok">Log out</button>
    </div>`);
  $('m-cancel').onclick = closeModal;
  $('m-ok').onclick = async () => {
    await storage.clearIdentity();
    clearListCaches();
    stopPolling();
    state.inbox = []; state.sent = [];
    identity = null;
    closeModal();
    $('main-app').hidden = true;
    $('login-username').value = '';
    $('login-password').value = '';
    $('login-status').innerHTML = '';
    $('auth-gate').hidden = false;
  };
});

// ---------------------------------------------------------------------
// Navigation
// ---------------------------------------------------------------------

let learnRendered = false;

function switchTab(name) {
  document.querySelectorAll('.nav-item').forEach((t) => t.classList.toggle('active', t.dataset.tab === name));
  document.querySelectorAll('#main-app .panel').forEach((p) => p.classList.remove('active'));
  $(`panel-${name}`).classList.add('active');
  window.scrollTo({ top: 0 });
  if (name === 'home') loadHome();
  if (name === 'inbox') loadInbox();
  if (name === 'downloads') loadDownloads();
  if (name === 'sent') loadSent();
  if (name === 'learn' && !learnRendered) {
    learnRendered = true;
    renderAbout($('learn-content'), { mode: 'app', onSend: () => switchTab('send') });
  }
}
document.querySelectorAll('.nav-item').forEach((t) => t.addEventListener('click', () => switchTab(t.dataset.tab)));
$('open-settings').addEventListener('click', () => { $('user-dropdown').hidden = true; switchTab('settings'); });
$('refresh-inbox').addEventListener('click', loadInbox);
$('refresh-sent').addEventListener('click', loadSent);
$('inbox-search').addEventListener('input', () => { inboxQuery = $('inbox-search').value; paintInbox(); });
document.querySelectorAll('#inbox-filters .chip').forEach((chip) =>
  chip.addEventListener('click', () => {
    document.querySelectorAll('#inbox-filters .chip').forEach((c) => c.classList.remove('active'));
    chip.classList.add('active');
    inboxFilter = chip.dataset.filter;
    paintInbox();
  }),
);

// ---------------------------------------------------------------------
// Modal
// ---------------------------------------------------------------------

function openModal(html) {
  $('view-modal-body').innerHTML = html;
  hydrateIcons($('view-modal-body'));
  enhancePasswordInputs($('view-modal-body'));
  $('view-modal').hidden = false;
}
function closeModal() {
  $('view-modal').hidden = true;
  $('view-modal-body').innerHTML = '';
}

// ---------------------------------------------------------------------
// Inbox
// ---------------------------------------------------------------------

// Saved copy of the last inbox/sent list, so a page refresh shows something
// instantly while the (slow) blockchain read happens in the background.
function readCache(key) {
  try { return JSON.parse(localStorage.getItem(key)); } catch (_) { return null; }
}
function writeCache(key, value) {
  try { localStorage.setItem(key, JSON.stringify(value)); } catch (_) { /* storage full/blocked */ }
}
function clearListCaches() {
  try {
    Object.keys(localStorage).filter((k) => k.startsWith('safedox-inbox-') || k.startsWith('safedox-sent-')).forEach((k) => localStorage.removeItem(k));
  } catch (_) { /* ignore */ }
}

function showUpdating(container) {
  const note = document.createElement('p');
  note.className = 'load-note';
  note.textContent = 'Updating…';
  container.appendChild(note);
}

const state = { inbox: [], sent: [] };
const downloadedIds = new Set(); // doc_ids saved as offline copies in this browser
let inboxDocs = [];
let inboxFilter = 'all';
let inboxQuery = '';

function docState(doc) {
  const expired = doc.expires_at && Date.now() / 1000 > doc.expires_at;
  return doc.erased ? 'erased' : doc.revoked ? 'revoked' : doc.key_ok === false ? 'oldkey' : expired ? 'expired' : doc.views_remaining <= 0 ? 'exhausted' : 'active';
}

// ---- "new document" tracking: which inbox items has this user already seen?
const seenKey = () => `safedox-seen-${identity.address}`;
function unseenIds(docs) {
  if (!FEATURES.notifications) return new Set();
  const seen = readCache(seenKey());
  if (!seen) return new Set();
  const set = new Set(seen);
  return new Set(docs.filter((d) => !set.has(d.doc_id)).map((d) => d.doc_id));
}
function markInboxSeen() {
  writeCache(seenKey(), state.inbox.map((d) => d.doc_id));
  updateBadge();
}
function updateBadge() {
  if (!identity || !FEATURES.notifications) return;
  if (!readCache(seenKey())) writeCache(seenKey(), state.inbox.map((d) => d.doc_id)); // first run: nothing is "new"
  const n = unseenIds(state.inbox).size;
  const badge = $('inbox-badge');
  badge.hidden = n === 0;
  badge.textContent = n > 9 ? '9+' : String(n);
  document.title = n ? `(${n}) SafeDox — private document sharing` : 'SafeDox — private document sharing';
}

async function loadInbox() {
  await refreshDownloadedIds();
  const container = $('inbox-content');
  const key = `safedox-inbox-${identity.address}`;
  const cached = readCache(key);

  if (cached) {
    if (!state.inbox.length) state.inbox = cached;
    renderInbox(cached);
    showUpdating(container);
  } else {
    container.innerHTML = '<div class="skeleton"></div><div class="skeleton"></div><p class="load-note">Reading your documents from the blockchain…</p>';
  }

  let docs;
  try {
    docs = await api.getInbox(identity.address);
  } catch (e) {
    if (cached) {
      renderInbox(cached);
      toast('Couldn’t refresh — showing your last saved list');
      return;
    }
    container.innerHTML = `${status.error(`Could not load inbox: ${e.message}`)}<button class="btn secondary" style="margin-top:12px" id="inbox-retry">Try again</button>`;
    $('inbox-retry').onclick = loadInbox;
    return;
  }
  writeCache(key, docs);
  state.inbox = docs;
  renderInbox(docs);
  if ($('panel-inbox').classList.contains('active')) markInboxSeen(); else updateBadge();
}

function renderInbox(docs) {
  inboxDocs = docs;
  paintInbox();
}

function paintInbox() {
  const container = $('inbox-content');
  $('inbox-toolbar').hidden = !FEATURES.inboxSearch || inboxDocs.length === 0;

  if (inboxDocs.length === 0) {
    container.innerHTML = `
      <div class="empty-state">
        <div class="big">${ico('inbox')}</div>
        <strong>Your vault is empty</strong>
        Documents sent to <b>@${escapeHtml(identity.username)}</b> will show up here.
      </div>`;
    return;
  }

  const q = inboxQuery.trim().toLowerCase();
  const docs = inboxDocs.filter((d) => {
    const st = docState(d);
    if (inboxFilter === 'active' && st !== 'active') return false;
    if (inboxFilter === 'done' && st === 'active') return false;
    if (q && !`${d.filename || ''} ${d.sender_username || ''}`.toLowerCase().includes(q)) return false;
    return true;
  });
  if (docs.length === 0) {
    container.innerHTML = `<div class="empty-state"><div class="big">${ico('search')}</div><strong>No matches</strong>Try a different search or filter.</div>`;
    return;
  }
  const unseen = unseenIds(inboxDocs);

  docs.sort((a, b) => b.timestamp - a.timestamp);
  const list = document.createElement('div');
  list.className = 'doc-list';

  for (const doc of docs) {
    const expired = doc.expires_at && Date.now() / 1000 > doc.expires_at;
    const state = docState(doc);
    const label = downloadedIds.has(doc.doc_id)
      ? 'Saved in Downloads'
      : doc.erased
      ? 'File erased by sender'
      : doc.revoked
      ? 'Revoked by sender'
      : doc.key_ok === false
      ? 'Locked to your previous key'
      : expired
      ? 'Expired'
      : doc.views_remaining <= 0
      ? 'View limit reached'
      : `${doc.views_remaining} view${doc.views_remaining === 1 ? '' : 's'} remaining`;
    const expiryNote = !expired && !doc.revoked && !doc.erased ? deadlineNote(doc.expires_at) : '';

    const name = doc.filename || `Document #${doc.doc_id}`;
    const from = doc.sender_username ? `@${escapeHtml(doc.sender_username)}` : escapeHtml(shorten(doc.sender));

    let pips = '';
    if (state === 'active' && doc.view_limit <= 10) {
      for (let i = 0; i < doc.view_limit; i++) pips += `<span class="pip${i < doc.views_remaining ? ' on' : ''}"></span>`;
      pips = `<div class="pips">${pips}</div>`;
    }

    const accessBadge = doc.allow_download
      ? `<span class="badge dl">${ico('download')}Download allowed</span>`
      : `<span class="badge viewonly">${ico('eye')}View only</span>`;

    const isNew = unseen.has(doc.doc_id);
    const card = document.createElement('div');
    card.className = `doc-card ${state === 'active' ? 'clickable' : state === 'oldkey' ? 'clickable oldkey' : 'disabled'}${isNew ? ' new' : ''}`;
    card.innerHTML = `
      ${fileIconHtml(doc.filename)}
      <div class="doc-info">
        <p class="doc-title">${isNew ? '<span class="new-pill">New</span>' : ''}${escapeHtml(name)}</p>
        <div class="doc-meta"><span class="from">from <b>${from}</b></span><span>${timeAgo(doc.timestamp)}</span>${accessBadge}${expiryNote}</div>
      </div>
      <div class="doc-side">${pips}<span class="doc-status ${state}">${label}</span>
        <button class="btn ghost sm icon-only inbox-del" title="Delete from my inbox" aria-label="Delete from my inbox">${ico('trash')}</button></div>`;
    card.querySelector('.inbox-del').addEventListener('click', (ev) => {
      ev.stopPropagation();
      openModal(`
        <h2>Delete from your inbox?</h2>
        <p><b>${escapeHtml(name)}</b> will be removed from your inbox. The sender and the on-chain record are not affected.${downloadedIds.has(doc.doc_id) ? ' Your offline copy in Downloads stays until you delete it there.' : ''}</p>
        <div class="modal-actions"><button class="btn secondary" id="m-cancel">Cancel</button><button class="btn danger" id="m-ok">Delete</button></div>`);
      $('m-cancel').onclick = closeModal;
      $('m-ok').onclick = async () => {
        try {
          await api.deleteFromInbox(doc.doc_id, identity.address);
          closeModal();
          toast('Removed from your inbox');
          loadInbox();
        } catch (e) {
          openModal(`<h2>Could not delete</h2><p>${escapeHtml(e.message)}</p><div class="modal-actions"><button class="btn secondary" id="m-close">Close</button></div>`);
          $('m-close').onclick = closeModal;
        }
      };
    });
    if (state === 'active') card.addEventListener('click', () => (downloadedIds.has(doc.doc_id) ? switchTab('downloads') : openConfirmModal(doc)));
    if (state === 'oldkey') card.addEventListener('click', () => openOldKeyModal(doc));
    list.appendChild(card);
  }
  container.innerHTML = '';
  container.appendChild(list);
}

// ---------------------------------------------------------------------
// Open flow: confirm → decrypt → in-page viewer
// ---------------------------------------------------------------------

/** The document was encrypted for an encryption key this account no longer has. Opening it would waste a view. */
function openOldKeyModal(doc) {
  openModal(`
    <h2>Locked to your previous key</h2>
    <p><b>${escapeHtml(doc.filename || `Document #${doc.doc_id}`)}</b> was encrypted for the encryption key you had before you set up this browser. That key can't be recovered, so this document can't be opened.</p>
    <div class="notice warn">${ico('alert')}<div>No view has been used. Ask <b>${doc.sender_username ? `@${escapeHtml(doc.sender_username)}` : 'the sender'}</b> to share it again — new documents will open normally, and your key is now backed up.</div></div>
    <div class="modal-actions"><button class="btn secondary" id="m-close">Close</button></div>`);
  $('m-close').onclick = closeModal;
}

function openConfirmModal(doc) {
  const name = doc.filename || `Document #${doc.doc_id}`;
  const kind = viewKind(doc.filename);
  const unknownType = doc.filename && !kind;
  const blocked = unknownType && !doc.allow_download;

  let notice = '';
  if (blocked) {
    notice = `<div class="notice warn">${ico('alert')}<div>This file type can't be previewed in SafeDox, and the sender hasn't allowed downloads — opening it would use up a view for nothing. Ask the sender for a PDF, image or Word (.docx) version.</div></div>`;
  } else if (unknownType) {
    notice = `<div class="notice">${ico('info')}<div>This file type can't be previewed, so you'll get a download button instead.</div></div>`;
  } else if (!doc.allow_download) {
    notice = `<div class="notice">${ico('eye')}<div>View only: you'll read it inside SafeDox. Downloading is turned off by the sender.</div></div>`;
  } else {
    notice = `<div class="notice">${ico('download')}<div>The sender allowed download. <b>Download to app</b> uses 1 view to save the document inside SafeDox, then you can open it offline from the <b>Downloads</b> tab as often as you like until it expires — no more views are used.</div></div>`;
  }

  openModal(`
    <h2>Open “${escapeHtml(name)}”?</h2>
    <p>${doc.allow_download
      ? `Downloading uses <b>1 view</b> to save a copy in SafeDox. After that you can open it as many times as you like until it expires.`
      : `This uses <b>1 of your ${doc.views_remaining}</b> remaining views. The smart contract counts it permanently — closing the viewer doesn't give it back.`}</p>
    ${notice}
    <div class="modal-actions">
      <button class="btn secondary" id="m-cancel">Cancel</button>
      <button class="btn primary" id="m-confirm" ${blocked ? 'disabled' : ''}>${doc.allow_download ? 'Download to app' : 'Use 1 view &amp; open'}</button>
    </div>`);
  $('m-cancel').onclick = closeModal;
  $('m-confirm').onclick = () => runAccessFlow(doc, !!doc.allow_download);
}

async function runAccessFlow(doc, save = false) {
  openModal(status.info('Checking your key…'));
  if (!(await localKeyIsCurrent())) {
    // Stop BEFORE the on-chain view is spent: this browser could never decrypt it anyway.
    showStaleKeyModal();
    return;
  }
  openModal(status.info('Verifying access on-chain, downloading &amp; decrypting…'));

  try {
    const result = await api.accessDocument(doc.doc_id, identity.address);
    const ciphertext = sdcrypto.base64ToBytes(result.ciphertext_b64);
    const wrappedKey = sdcrypto.base64ToBytes(result.wrapped_key_b64);
    const aesKey = await sdcrypto.unwrapAesKey(wrappedKey, identity.privateKeyJwk);
    const plaintext = await sdcrypto.decryptDocument(ciphertext, aesKey);
    const fromName = doc.sender_username ? `@${doc.sender_username}` : shorten(doc.sender);
    if (save) {
      await storage.saveDownload({
        key: `${identity.address}:${doc.doc_id}`, owner: identity.address, doc_id: doc.doc_id,
        filename: result.filename || doc.filename || `document-${doc.doc_id}`, from: fromName,
        ciphertext, wrapped_key: wrappedKey,
        deadline: doc.expires_at || Math.floor(Date.now() / 1000) + 5 * 86400, saved_at: Date.now(),
      });
      downloadedIds.add(doc.doc_id);
    }
    const left = result.views_remaining;
    toast(save ? 'Saved to Downloads — available offline. No more views will be used.'
      : left > 0 ? `1 view used — ${left} view${left === 1 ? '' : 's'} left` : 'Last view used — this document is now closed.');

    closeModal();
    await showViewer({
      bytes: plaintext,
      filename: result.filename || doc.filename || `document-${doc.doc_id}`,
      allowDownload: !!result.allow_download,
      viewsRemaining: result.views_remaining,
      from: fromName,
      subText: save ? 'Saved to Downloads · no more views will be used' : '',
    });
  } catch (e) {
    const isTamper = e.message && e.message.includes('TAMPER DETECTED');
    const isWrongKey = e.message && e.message.includes('Key unwrap failed');
    const shown = isWrongKey
      ? 'This document was encrypted for an older encryption key of yours, not the one saved in this browser, so it cannot be decrypted. Ask the sender to send it to you again (new documents always use your current key).'
      : e.message;
    openModal(`
      <h2>${isTamper ? 'Tamper detected — access blocked' : 'Could not open document'}</h2>
      <p>${escapeHtml(shown)}</p>
      <div class="modal-actions"><button class="btn secondary" id="m-close">Close</button></div>`);
    $('m-close').onclick = () => {
      closeModal();
      loadInbox();
    };
  }
}

// ---------------------------------------------------------------------
// Sent tab (with revoke)
// ---------------------------------------------------------------------

async function loadSent() {
  const container = $('sent-content');
  const key = `safedox-sent-${identity.address}`;
  const cached = readCache(key);

  if (cached) {
    renderSent(cached);
    showUpdating(container);
  } else {
    container.innerHTML = '<div class="skeleton"></div><div class="skeleton"></div><p class="load-note">Reading your documents from the blockchain…</p>';
  }

  let docs;
  try {
    docs = await api.getSent(identity.address);
  } catch (e) {
    if (cached) {
      renderSent(cached);
      toast('Couldn’t refresh — showing your last saved list');
      return;
    }
    container.innerHTML = `${status.error(`Could not load sent documents: ${e.message}`)}<button class="btn secondary" style="margin-top:12px" id="sent-retry">Try again</button>`;
    $('sent-retry').onclick = loadSent;
    return;
  }
  writeCache(key, docs);
  state.sent = docs;
  renderSent(docs);
}

function renderSent(docs) {
  const container = $('sent-content');

  if (docs.length === 0) {
    container.innerHTML = `
      <div class="empty-state">
        <div class="big">${ico('send')}</div>
        <strong>Nothing sent yet</strong>
        Documents you share will be tracked here, where you can revoke them any time.
      </div>`;
    return;
  }

  const list = document.createElement('div');
  list.className = 'doc-list';
  for (const doc of docs) {
    const expired = doc.expires_at && Date.now() / 1000 > doc.expires_at;
    const state = docState(doc);
    const used = doc.view_limit - doc.views_remaining;
    const label = { erased: 'File erased', revoked: 'Revoked', expired: 'Expired', exhausted: 'All views used', active: 'Active' }[state];
    const to = doc.receiver_username ? `@${escapeHtml(doc.receiver_username)}` : escapeHtml(shorten(doc.receiver));
    const accessBadge = doc.allow_download
      ? `<span class="badge dl">${ico('download')}Download allowed</span>`
      : `<span class="badge viewonly">${ico('eye')}View only</span>`;
    const expiryNote = doc.expires_at && state === 'active' ? `<span>expires ${timeUntil(doc.expires_at)}</span>` : '';

    const card = document.createElement('div');
    card.className = `doc-card sent${state === 'active' ? '' : ' disabled'}`;
    card.dataset.docId = doc.doc_id;
    card.innerHTML = `
      ${fileIconHtml(doc.filename)}
      <div class="doc-info">
        <p class="doc-title">${escapeHtml(doc.filename || `Document #${doc.doc_id}`)}</p>
        <div class="doc-meta"><span class="from">to <b>${to}</b></span><span>${timeAgo(doc.timestamp)}</span>${accessBadge}${expiryNote}</div>
        <div class="sent-bar"><i style="width:${Math.round((used / doc.view_limit) * 100)}%"></i></div>
      </div>
      <div class="doc-side">
        <span class="doc-status ${state}">${label} · ${used}/${doc.view_limit} viewed</span>
        <div class="btn-row end">
          <button class="btn ghost sm" data-record="${doc.doc_id}">${ico('hash')}On-chain record</button>
          ${state === 'active' ? `<button class="btn ghost sm" data-revoke="${doc.doc_id}">${ico('ban')}Revoke</button>` : ''}
          ${doc.erased ? '' : `<button class="btn ghost sm" data-erase="${doc.doc_id}">${ico('trash')}Erase file</button>`}
        </div>
      </div>`;
    list.appendChild(card);
  }
  container.innerHTML = '';
  container.appendChild(list);

  container.querySelectorAll('[data-record]').forEach((btn) =>
    btn.addEventListener('click', () => openRecordModal(docs.find((d) => d.doc_id === Number(btn.dataset.record)))),
  );

  container.querySelectorAll('[data-erase]').forEach((btn) =>
    btn.addEventListener('click', () => {
      const id = Number(btn.dataset.erase);
      openModal(`
        <h2>Erase this file from IPFS?</h2>
        <p>The encrypted file is <b>unpinned from Pinata</b> and stops being available — nobody, including the receiver, will be able to open it again. This is your right to erasure.</p>
        <div class="notice">${ico('hash')}<div>The blockchain keeps the record that this document was shared (who, when, view limit and views used). That audit trail contains no document content and can't be removed.</div></div>
        <div class="modal-actions">
          <button class="btn secondary" id="m-cancel">Keep it</button>
          <button class="btn danger" id="m-ok">Erase file</button>
        </div>`);
      $('m-cancel').onclick = closeModal;
      $('m-ok').onclick = async () => {
        $('m-ok').disabled = true;
        $('m-ok').textContent = 'Erasing…';
        try {
          await api.eraseDocument(id, identity.address);
          closeModal();
          toast('File erased from IPFS — on-chain record kept');
        } catch (e) {
          openModal(`<h2>Could not erase</h2><p>${escapeHtml(e.message)}</p><div class="modal-actions"><button class="btn secondary" id="m-close">Close</button></div>`);
          $('m-close').onclick = closeModal;
        }
        loadSent();
      };
    }),
  );

  container.querySelectorAll('[data-revoke]').forEach((btn) =>
    btn.addEventListener('click', () => {
      const id = Number(btn.dataset.revoke);
      openModal(`
        <h2>Revoke this document?</h2>
        <p>The receiver will immediately lose access, even if they have views left. This is recorded on-chain and can't be undone.</p>
        <div class="modal-actions">
          <button class="btn secondary" id="m-cancel">Keep it</button>
          <button class="btn danger" id="m-ok">Revoke</button>
        </div>`);
      $('m-cancel').onclick = closeModal;
      $('m-ok').onclick = async () => {
        $('m-ok').disabled = true;
        $('m-ok').textContent = 'Revoking…';
        try {
          await api.revokeDocument(id, identity.address);
          closeModal();
          toast('Document revoked');
        } catch (e) {
          openModal(`<h2>Could not revoke</h2><p>${escapeHtml(e.message)}</p><div class="modal-actions"><button class="btn secondary" id="m-close">Close</button></div>`);
          $('m-close').onclick = closeModal;
        }
        loadSent();
      };
    }),
  );
}

/** The permanent on-chain audit record for a document (what the smart contract stores). */
function openRecordModal(doc) {
  if (!doc) return;
  const stateText = { oldkey: 'Locked to a previous key', erased: 'File erased from IPFS', revoked: 'Access revoked', expired: 'Expired', exhausted: 'View limit reached', active: 'Active' }[docState(doc)];
  const who = (addr, name) => `${name ? `<b>@${escapeHtml(name)}</b><br>` : ''}<code>${escapeHtml(addr)}</code>`;
  const row = (k, v) => `<div class="rec-row"><span>${k}</span><div>${v}</div></div>`;
  openModal(`
    <h2>On-chain record</h2>
    <p>What the SafeDox smart contract stores on Ethereum Sepolia for this document.</p>
    <div class="record">
      ${row('Document ID', `#${doc.doc_id}`)}
      ${row('File', escapeHtml(doc.filename || '—'))}
      ${row('IPFS CID', `<code>${escapeHtml(doc.cid)}</code>`)}
      ${row('Sender', who(doc.sender, doc.sender_username || (doc.sender.toLowerCase() === identity.address.toLowerCase() ? identity.username : '')))}
      ${row('Receiver', who(doc.receiver, doc.receiver_username))}
      ${row('Views', `${doc.view_limit - doc.views_remaining} used of ${doc.view_limit} (${doc.views_remaining} remaining)`)}
      ${row('Shared', new Date(Number(doc.timestamp) * 1000).toLocaleString())}
      ${row('Status', stateText)}
      ${row('Network', escapeHtml(chainConfig.network))}
      ${row('Contract', explorerLink('address', chainConfig.contract_address))}
      ${row('Share transaction', '<span id="rec-share">…</span>')}
    </div>
    <h3 class="rec-h">Access history</h3>
    <div class="record" id="rec-history"><div class="rec-row"><span>Loading…</span><div></div></div></div>
    ${doc.erased ? `<div class="notice">${ico('check')}<div>The file was erased from IPFS, but this record remains intact — that's the audit trail.</div></div>` : ''}
    <div class="modal-actions"><button class="btn secondary" id="m-close">Close</button></div>`);
  $('m-close').onclick = closeModal;

  api.getHistory(doc.doc_id).then((h) => {
    if (!$('rec-share')) return; // modal closed meanwhile
    $('rec-share').innerHTML = explorerLink('tx', h.share_tx) + (h.share_tx ? '' : ' <small>(shared before transaction hashes were recorded — see the contract on Etherscan)</small>');
    $('rec-history').innerHTML = h.accesses.length
      ? h.accesses.map((a, i) => `<div class="rec-row"><span>Open #${i + 1}</span><div>${new Date(a.time * 1000).toLocaleString()} · ${a.views_remaining} view${a.views_remaining === 1 ? '' : 's'} left${a.tx ? `<br>${explorerLink('tx', a.tx)}` : ''}</div></div>`).join('')
      : '<div class="rec-row"><span>—</span><div>Not opened yet (opens before this update are visible on Etherscan under the contract’s events).</div></div>';
  }).catch(() => { if ($('rec-share')) $('rec-share').textContent = 'unavailable'; });
}

// ---------------------------------------------------------------------
// Key backup
// ---------------------------------------------------------------------

function showBackupStatus(has) {
  $('key-status').innerHTML = has
    ? `<span class="badge dl">${ico('check')}Backed up</span> Your key is saved (encrypted with your password). You can log in on any device and open your documents.`
    : `<span class="badge warn">${ico('alert')}Not backed up</span> Logging in on another device, or after logging out, would make your received documents unreadable.`;
  $('key-backup-label').textContent = has ? 'Update backup' : 'Back up now';
}

async function checkBackupBanner() {
  const banner = $('backup-banner');
  banner.hidden = true;
  $('key-card').hidden = !FEATURE_KEY_BACKUP;
  if (!FEATURE_KEY_BACKUP) return;
  try {
    const user = await api.getUser(identity.username);
    showBackupStatus(user.has_backup);
    if (user.has_backup) return;
  } catch (_) {
    return;
  }
  banner.innerHTML = `${ico('key')}<div><b>Back up your encryption key.</b> Without a backup, logging in on another device (or after logging out) means documents sent to you can't be opened.</div><button class="btn primary sm" id="banner-backup">Back up now</button>`;
  banner.hidden = false;
  $('banner-backup').onclick = openBackupModal;
}

function openBackupModal() {
  $('user-dropdown').hidden = true;
  openModal(`
    <h2>Back up your key</h2>
    <p>Your key is encrypted with your password in this browser before it's stored. SafeDox can't read it, and only your password restores it.</p>
    <div class="field"><label for="backup-pw">Confirm your password</label><input type="password" id="backup-pw" autocomplete="current-password" /></div>
    <div id="backup-status"></div>
    <div class="modal-actions">
      <button class="btn secondary" id="m-cancel">Cancel</button>
      <button class="btn primary" id="m-ok">Back up</button>
    </div>`);
  $('m-cancel').onclick = closeModal;
  $('backup-pw').focus();
  const go = async () => {
    const pw = $('backup-pw').value;
    if (!pw) return;
    $('m-ok').disabled = true;
    $('backup-status').innerHTML = status.info('Encrypting and saving…');
    try {
      await api.saveKeyBackup(identity.username, pw, await sdcrypto.encryptKeyBackup(identity.privateKeyJwk, pw));
      closeModal();
      $('backup-banner').hidden = true;
      showBackupStatus(true);
      toast('Key backed up');
    } catch (e) {
      $('backup-status').innerHTML = status.error(e.message);
      $('m-ok').disabled = false;
    }
  };
  $('m-ok').onclick = go;
  $('backup-pw').addEventListener('keydown', (e) => e.key === 'Enter' && go());
}
$('backup-key').addEventListener('click', openBackupModal);
$('key-backup-btn').addEventListener('click', openBackupModal);

// ---------------------------------------------------------------------
// Home dashboard
// ---------------------------------------------------------------------

function greetingWord() {
  const h = new Date().getHours();
  return h < 5 ? 'Working late' : h < 12 ? 'Good morning' : h < 18 ? 'Good afternoon' : 'Good evening';
}

async function loadHome() {
  const inboxKey = `safedox-inbox-${identity.address}`;
  const sentKey = `safedox-sent-${identity.address}`;
  if (!state.inbox.length) state.inbox = readCache(inboxKey) || [];
  if (!state.sent.length) state.sent = readCache(sentKey) || [];
  renderHome();

  const [inbox, sent] = await Promise.allSettled([api.getInbox(identity.address), api.getSent(identity.address)]);
  if (!identity) return; // logged out meanwhile
  if (inbox.status === 'fulfilled') { state.inbox = inbox.value; writeCache(inboxKey, inbox.value); }
  if (sent.status === 'fulfilled') { state.sent = sent.value; writeCache(sentKey, sent.value); }
  updateBadge();
  if ($('panel-home').classList.contains('active')) renderHome();
}

function renderHome() {
  const el = $('home-content');
  const inbox = state.inbox;
  const sent = state.sent;
  const ready = inbox.filter((d) => docState(d) === 'active').length;
  const fresh = unseenIds(inbox).size;
  const liveShares = sent.filter((d) => docState(d) === 'active').length;
  const viewsUsed = sent.reduce((n, d) => n + (d.view_limit - d.views_remaining), 0);

  const activity = [
    ...inbox.map((d) => ({ kind: 'in', doc: d, who: d.sender_username ? `@${d.sender_username}` : shorten(d.sender) })),
    ...sent.map((d) => ({ kind: 'out', doc: d, who: d.receiver_username ? `@${d.receiver_username}` : shorten(d.receiver) })),
  ].sort((a, b) => b.doc.timestamp - a.doc.timestamp).slice(0, 6);

  const dismissed = (() => { try { return localStorage.getItem('safedox-install-dismissed') === '1'; } catch (_) { return false; } })();
  const installCard = installState.canInstall && !dismissed
    ? `<div class="install-card"><span class="q-icon">${ico('smartphone')}</span><div><strong>Install SafeDox</strong>Open it like a normal app — full screen, with its own icon.</div><button class="btn primary sm" id="home-install">Install</button><button class="link-btn" id="home-install-dismiss" style="color:var(--text-muted)">Not now</button></div>`
    : '';

  el.innerHTML = `
    <div class="greeting">
      <span class="eyebrow">${greetingWord()}</span>
      <h1>@${escapeHtml(identity.username)}</h1>
      <p>${fresh ? `You have <b>${fresh}</b> new document${fresh === 1 ? '' : 's'} waiting.` : ready ? `You have <b>${ready}</b> document${ready === 1 ? '' : 's'} ready to open.` : 'Your vault is up to date.'}</p>
    </div>
    ${installCard}
    <div class="stat-grid">
      ${FEATURES.notifications ? `<div class="stat clickable${fresh ? ' hot' : ''}" data-go="inbox"><div class="s-icon">${ico('inbox')}</div><div class="s-num">${fresh}</div><div class="s-label">New in inbox</div></div>` : ''}
      <div class="stat clickable" data-go="inbox"><div class="s-icon">${ico('eye')}</div><div class="s-num">${ready}</div><div class="s-label">Ready to open</div></div>
      <div class="stat clickable" data-go="sent"><div class="s-icon">${ico('send')}</div><div class="s-num">${liveShares}</div><div class="s-label">Active shares</div></div>
      <div class="stat"><div class="s-icon">${ico('hash')}</div><div class="s-num">${viewsUsed}</div><div class="s-label">Views used on yours</div></div>
    </div>

    <div class="section-title"><h2>Quick actions</h2></div>
    <div class="quick-grid">
      <button class="quick" data-go="send"><div class="q-icon">${ico('send')}</div><div><strong>Share a document</strong><span>Encrypt and share with an @username.</span></div></button>
      <button class="quick" data-go="inbox"><div class="q-icon">${ico('inbox')}</div><div><strong>My Documents</strong><span>Read what people shared with you.</span></div></button>
      <button class="quick" data-go="learn"><div class="q-icon">${ico('book')}</div><div><strong>How it works</strong><span>The tech behind your privacy.</span></div></button>
    </div>

    <div class="section-title"><h2>Recent activity</h2>${activity.length ? '<button class="link-btn" data-go="inbox">View inbox</button>' : ''}</div>
    ${activity.length ? `<div class="activity">${activity.map((a) => `
      <div class="act-row" data-go="${a.kind === 'in' ? 'inbox' : 'sent'}">
        <span class="act-ico ${a.kind === 'out' ? 'out' : ''}">${ico(a.kind === 'in' ? 'download' : 'send')}</span>
        <div class="act-text"><strong>${escapeHtml(a.doc.filename || `Document #${a.doc.doc_id}`)}</strong><span>${a.kind === 'in' ? 'Received from' : 'Sent to'} ${escapeHtml(a.who)}</span></div>
        <span class="act-time">${timeAgo(a.doc.timestamp)}</span>
      </div>`).join('')}</div>`
    : `<div class="empty-state"><div class="big">${ico('sparkle')}</div><strong>Nothing here yet</strong>Send your first document, or share your username <b>@${escapeHtml(identity.username)}</b> so others can send to you.</div>`}

    <div class="section-title"><h2>Your protection</h2></div>
    <div class="security-card">
      <div class="sec-item">${ico('shield')}<div><b>Encrypted on this device</b><span>Files are sealed before upload.</span></div></div>
      <div class="sec-item">${ico('eye')}<div><b>View-only by default</b><span>No downloads unless the sender allows.</span></div></div>
      <div class="sec-item">${ico('hash')}<div><b>Limits enforced on-chain</b><span>View counts can't be tampered with.</span></div></div>
      <div class="sec-item">${ico('fingerprint')}<div><b>Tamper checks</b><span>Every document is verified before it opens.</span></div></div>
    </div>`;

  el.querySelectorAll('[data-go]').forEach((n) => n.addEventListener('click', () => switchTab(n.dataset.go)));
  $('home-install')?.addEventListener('click', promptInstall);
  $('home-install-dismiss')?.addEventListener('click', () => {
    try { localStorage.setItem('safedox-install-dismissed', '1'); } catch (_) { /* ignore */ }
    renderHome();
  });
}

// ---------------------------------------------------------------------
// New-document notifications (polls while the app is open)
// ---------------------------------------------------------------------

let pollTimer = null;

function startPolling() {
  stopPolling();
  if (!FEATURES.notifications) return;
  pollTimer = setInterval(pollInbox, 60000);
}
function stopPolling() {
  clearInterval(pollTimer);
  pollTimer = null;
  document.title = 'SafeDox — private document sharing';
}
document.addEventListener('visibilitychange', () => document.visibilityState === 'visible' && identity && pollInbox());

async function pollInbox() {
  if (!identity || document.visibilityState !== 'visible' || !navigator.onLine) return;
  try {
    const docs = await api.getInbox(identity.address);
    const before = new Set(state.inbox.map((d) => d.doc_id));
    const arrived = docs.filter((d) => !before.has(d.doc_id));
    state.inbox = docs;
    writeCache(`safedox-inbox-${identity.address}`, docs);
    if ($('panel-inbox').classList.contains('active')) { renderInbox(docs); markInboxSeen(); }
    else {
      updateBadge();
      if ($('panel-home').classList.contains('active')) renderHome();
    }
    if (arrived.length) {
      const d = arrived[0];
      toast(`New document${d.sender_username ? ` from @${d.sender_username}` : ''}${arrived.length > 1 ? ` (+${arrived.length - 1} more)` : ''}`);
    }
  } catch (_) { /* quiet: next poll will try again */ }
}

// ---------------------------------------------------------------------
// Settings
// ---------------------------------------------------------------------

let installState = { canInstall: false, installed: false };
onInstallState((st) => {
  installState = st;
  $('install-app').hidden = !st.canInstall;
  $('install-hint').textContent = st.installed
    ? 'SafeDox is installed on this device.'
    : st.canInstall
    ? 'Add it to your home screen or desktop and open it like a normal app.'
    : 'To install: use your browser menu → “Install app” (Chrome/Edge) or “Add to Home Screen” (iPhone).';
  if (identity && $('panel-home').classList.contains('active')) renderHome();
});
$('install-app').addEventListener('click', promptInstall);

$('set-copy-username').addEventListener('click', () => { navigator.clipboard.writeText(identity.username); toast('Username copied'); });
$('set-copy-address').addEventListener('click', () => { navigator.clipboard.writeText(identity.address); toast('Address copied'); });
$('clear-cache').addEventListener('click', () => {
  clearListCaches();
  state.inbox = []; state.sent = [];
  toast('Saved lists cleared');
});
$('settings-logout').addEventListener('click', () => $('logout-button').click());

$('cp-new').addEventListener('input', () => renderStrength('cp', $('cp-new').value, identity?.username || ''));
$('cp-button').addEventListener('click', async () => {
  const out = $('cp-status');
  const oldPw = $('cp-old').value;
  const newPw = $('cp-new').value;
  if (!oldPw) { out.innerHTML = status.error('Enter your current password.'); return; }
  const strength = checkPassword(newPw, identity.username);
  if (!strength.ok) { out.innerHTML = status.error(newPw.length < 8 ? 'New password must be at least 8 characters.' : 'New password is too weak or too common.'); return; }
  if (newPw !== $('cp-confirm').value) { out.innerHTML = status.error('The new passwords don’t match.'); return; }

  $('cp-button').disabled = true;
  out.innerHTML = status.info('Updating password…');
  try {
    // If the account has an encrypted key backup, it must be re-encrypted with the new password.
    const acct = await api.login(identity.username, oldPw);
    const keyBackup = acct.key_backup ? await sdcrypto.encryptKeyBackup(identity.privateKeyJwk, newPw) : undefined;
    await api.changePassword(identity.username, oldPw, newPw, keyBackup);
    ['cp-old', 'cp-new', 'cp-confirm'].forEach((id) => ($(id).value = ''));
    $('cp-strength').hidden = true;
    out.innerHTML = status.ok('Password updated.');
    toast('Password updated');
  } catch (e) {
    out.innerHTML = status.error(e.message);
  } finally {
    $('cp-button').disabled = false;
  }
});

// ---------------------------------------------------------------------
// Welcome tour (once per user)
// ---------------------------------------------------------------------

const TOUR = [
  { icon: 'shield', title: (n) => `Welcome, @${n}`, text: 'Your vault is ready. Everything you send is sealed on this device before it ever leaves — not even SafeDox can read it.' },
  { icon: 'send', title: () => 'Send to a username', text: 'Pick a file, type an @username, and choose how many times it can be opened and when it expires. No long addresses to copy.' },
  { icon: 'eye', title: () => 'You stay in control', text: 'Receivers read documents inside SafeDox, view-only by default. Revoke any document instantly from the Sent tab.' },
];

function maybeShowWelcome() {
  if (!FEATURES.welcomeTour) return;
  const key = `safedox-welcomed-${identity.username.toLowerCase()}`;
  let done = false;
  try { done = localStorage.getItem(key) === '1'; } catch (_) { /* ignore */ }
  if (done) return;
  const finish = () => {
    try { localStorage.setItem(key, '1'); } catch (_) { /* ignore */ }
    closeModal();
  };
  let step = 0;
  const draw = () => {
    const t = TOUR[step];
    const last = step === TOUR.length - 1;
    openModal(`
      <div class="tour-art">${ico(t.icon)}</div>
      <h2>${escapeHtml(t.title(identity.username))}</h2>
      <p>${t.text}</p>
      <div class="tour-dots">${TOUR.map((_, i) => `<i class="${i === step ? 'on' : ''}"></i>`).join('')}</div>
      <div class="modal-actions">
        <button class="btn secondary" id="tour-skip">${last ? 'Back' : 'Skip'}</button>
        <button class="btn primary" id="tour-next">${last ? 'Get started' : 'Next'}</button>
      </div>`);
    $('tour-skip').onclick = () => { if (last) { step--; draw(); } else finish(); };
    $('tour-next').onclick = () => { if (last) finish(); else { step++; draw(); } };
  };
  setTimeout(() => { if ($('view-modal').hidden) draw(); }, 500); // never replace a dialog the user already opened
}

// ---------------------------------------------------------------------
// Public "How it works" (before login)
// ---------------------------------------------------------------------

$('auth-learn').addEventListener('click', () => {
  renderAbout($('about-sheet-body'), {
    mode: 'public',
    onSignup: () => {
      $('about-sheet').hidden = true;
      document.querySelector('[data-authtab="register"]').click();
      $('register-username').focus();
    },
  });
  $('about-sheet').hidden = false;
  $('about-sheet-body').scrollTop = 0;
});
$('about-close').addEventListener('click', () => ($('about-sheet').hidden = true));
document.addEventListener('keydown', (e) => e.key === 'Escape' && !$('about-sheet').hidden && ($('about-sheet').hidden = true));

// ---------------------------------------------------------------------
// Secure in-page viewer
// ---------------------------------------------------------------------
// Be clear about what this does: the document is decrypted in memory and
// drawn inside the page (PDFs and images onto <canvas>, so there is no
// browser PDF toolbar or "Save image as"). No download link exists unless
// the sender allowed it. Right-click, save/print/copy shortcuts and
// printing are blocked, and a watermark with the viewer's username is
// overlaid. These are strong deterrents, but a browser can't stop a
// screenshot or a determined person using developer tools.

const PDFJS = '/vendor/pdf.min.js';
const PDFJS_WORKER = '/vendor/pdf.worker.min.js';
const MAMMOTH = '/vendor/mammoth.browser.min.js';
const ZOOMS = [0.5, 0.75, 1, 1.25, 1.5, 2, 3];

const scriptCache = {};
function loadScript(src) {
  if (!scriptCache[src]) {
    scriptCache[src] = new Promise((resolve, reject) => {
      const el = document.createElement('script');
      el.src = src;
      el.onload = resolve;
      el.onerror = () => { delete scriptCache[src]; reject(new Error('Could not load the viewer component. Check your connection and try again.')); };
      document.head.appendChild(el);
    });
  }
  return scriptCache[src];
}

let viewerSession = 0; // bumps on each open/close so stale async renders stop
let viewerCleanup = [];
let viewerCtl = null; // { setZoom(z) } for the current PDF/image
let viewerZoom = 1;

const blockEvent = (e) => e.preventDefault();
function blockShortcuts(e) {
  const mod = e.ctrlKey || e.metaKey;
  if (mod && ['s', 'p', 'c', 'x', 'a', 'u'].includes(e.key.toLowerCase())) e.preventDefault();
  if (e.key === 'F12') e.preventDefault();
}

function setZoom(z) {
  viewerZoom = z;
  $('zoom-level').textContent = `${Math.round(z * 100)}%`;
  viewerCtl?.setZoom(z);
}
function stepZoom(dir) {
  let idx = ZOOMS.findIndex((v) => v >= viewerZoom - 0.001);
  if (idx < 0) idx = ZOOMS.length - 1;
  setZoom(ZOOMS[Math.max(0, Math.min(ZOOMS.length - 1, idx + dir))]);
}
$('zoom-in').addEventListener('click', () => stepZoom(1));
$('zoom-out').addEventListener('click', () => stepZoom(-1));
$('zoom-level').addEventListener('click', () => setZoom(1));
document.addEventListener('keydown', (e) => {
  if ($('viewer').hidden || $('viewer-tools').hidden || e.ctrlKey || e.metaKey) return;
  if (e.key === '+' || e.key === '=') stepZoom(1);
  if (e.key === '-') stepZoom(-1);
  if (e.key === '0') setZoom(1);
});

async function showViewer({ bytes, filename, allowDownload, viewsRemaining, from, subText = '' }) {
  const session = ++viewerSession;
  viewerCleanup.forEach((fn) => fn());
  viewerCleanup = [];
  const viewer = $('viewer');
  const stage = $('viewer-stage');
  stage.innerHTML = '';
  stage.scrollTop = 0;

  const kind = viewKind(filename);
  viewerCtl = null;
  viewerZoom = 1;
  $('zoom-level').textContent = '100%';
  $('viewer-page').hidden = true;
  $('viewer-tools').hidden = !(kind === 'pdf' || kind === 'image');

  $('viewer-icon').outerHTML = fileIconHtml(filename).replace('class="fi-file', 'id="viewer-icon" class="fi-file');
  $('viewer-name').textContent = filename;
  $('viewer-sub').textContent = subText ? `from ${from} · ${subText}` : `from ${from} · ${viewsRemaining} view${viewsRemaining === 1 ? '' : 's'} left`;
  const badge = $('viewer-badge');
  badge.className = `badge ${allowDownload ? 'dl' : 'viewonly'}`;
  badge.innerHTML = allowDownload ? `${ico('download')}Download allowed` : `${ico('eye')}View only`;

  // Download: exists only when the sender explicitly allowed it.
  const dl = $('viewer-download');
  dl.hidden = true;
  dl.removeAttribute('href');
  // Saving to the device's file system is intentionally not offered: documents live only inside SafeDox (Downloads tab).

  buildWatermark(identity.username);
  hydrateIcons(viewer);
  viewer.hidden = false;
  document.body.style.overflow = 'hidden';

  if (true) {
    document.addEventListener('contextmenu', blockEvent, true);
    document.addEventListener('copy', blockEvent, true);
    document.addEventListener('dragstart', blockEvent, true);
    document.addEventListener('keydown', blockShortcuts, true);
    viewerCleanup.push(() => {
      document.removeEventListener('contextmenu', blockEvent, true);
      document.removeEventListener('copy', blockEvent, true);
      document.removeEventListener('dragstart', blockEvent, true);
      document.removeEventListener('keydown', blockShortcuts, true);
    });
  }

  stage.innerHTML = `<div class="viewer-msg"><div class="spinner" style="margin:0 auto 12px"></div>Rendering…</div>`;
  try {
    const frag = document.createDocumentFragment();
    if (kind === 'pdf') await renderPdf(bytes, stage, session);
    else if (kind === 'image') await renderImage(bytes, frag);
    else if (kind === 'text') renderText(bytes, frag);
    else if (kind === 'docx') await renderDocx(bytes, frag, allowDownload);
    else {
      frag.appendChild(messageEl(
        'No preview for this file type',
        allowDownload ? 'Use the Download button above to save it.' : 'The sender has not allowed downloads.',
      ));
    }
    if (session !== viewerSession) return;
    if (kind !== 'pdf') {
      stage.innerHTML = '';
      stage.appendChild(frag);
    }
  } catch (e) {
    if (session !== viewerSession) return;
    stage.innerHTML = '';
    stage.appendChild(messageEl('Could not display this file', e.message));
  }
}

function messageEl(title, text) {
  const d = document.createElement('div');
  d.className = 'viewer-msg';
  d.innerHTML = `<strong>${escapeHtml(title)}</strong>${escapeHtml(text)}`;
  return d;
}

function closeViewer() {
  viewerSession++;
  viewerCtl = null;
  $('viewer').hidden = true;
  $('viewer-tools').hidden = true;
  $('viewer-stage').innerHTML = ''; // drops canvases / decrypted content
  $('viewer-watermark').innerHTML = '';
  document.body.style.overflow = '';
  viewerCleanup.forEach((fn) => fn());
  viewerCleanup = [];
  loadInbox();
}
$('viewer-close').addEventListener('click', closeViewer);
document.addEventListener('keydown', (e) => {
  if (e.key === 'Escape' && !$('viewer').hidden) closeViewer();
});

function buildWatermark(username) {
  const wm = $('viewer-watermark');
  wm.innerHTML = '';
  const text = `@${username} · SafeDox`;
  const stepX = 300;
  const stepY = 170;
  for (let y = 0; y < window.innerHeight + stepY; y += stepY) {
    for (let x = -60; x < window.innerWidth + stepX; x += stepX) {
      const el = document.createElement('span');
      el.textContent = text;
      el.style.left = `${x + ((y / stepY) % 2) * 120}px`;
      el.style.top = `${y}px`;
      wm.appendChild(el);
    }
  }
}

async function renderPdf(bytes, stage, session) {
  await loadScript(PDFJS);
  const lib = window.pdfjsLib;
  lib.GlobalWorkerOptions.workerSrc = PDFJS_WORKER;
  const pdf = await lib.getDocument({ data: bytes.slice(), standardFontDataUrl: '/vendor/standard_fonts/' }).promise;
  const total = pdf.numPages;
  const chip = $('viewer-page');
  chip.hidden = false;
  chip.textContent = `Page 1 of ${total}`;

  const updatePage = () => {
    const mid = stage.getBoundingClientRect().top + stage.clientHeight * 0.4;
    let current = 1;
    stage.querySelectorAll('canvas').forEach((c, i) => { if (c.getBoundingClientRect().top <= mid) current = i + 1; });
    chip.textContent = `Page ${current} of ${total}`;
  };
  stage.addEventListener('scroll', updatePage, { passive: true });
  viewerCleanup.push(() => stage.removeEventListener('scroll', updatePage));

  let token = 0;
  const draw = async () => {
    const mine = ++token;
    const ratio = stage.scrollHeight > stage.clientHeight ? stage.scrollTop / stage.scrollHeight : 0;
    stage.innerHTML = '';
    const cssWidth = Math.min(stage.clientWidth - 32, 900) * viewerZoom;
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    for (let n = 1; n <= total; n++) {
      if (session !== viewerSession || mine !== token) return; // closed, or a newer zoom took over
      const page = await pdf.getPage(n);
      const base = page.getViewport({ scale: 1 });
      const viewport = page.getViewport({ scale: (cssWidth / base.width) * dpr });
      const canvas = document.createElement('canvas');
      canvas.width = viewport.width;
      canvas.height = viewport.height;
      canvas.style.width = `${cssWidth}px`;
      stage.appendChild(canvas);
      await page.render({ canvasContext: canvas.getContext('2d'), viewport }).promise;
    }
    if (session === viewerSession && mine === token) {
      if (ratio) stage.scrollTop = ratio * stage.scrollHeight;
      updatePage();
    }
  };
  viewerCtl = { setZoom: () => draw() };
  await draw();
}

async function renderImage(bytes, frag) {
  const bitmap = await createImageBitmap(new Blob([bytes]));
  const canvas = document.createElement('canvas');
  canvas.width = bitmap.width;
  canvas.height = bitmap.height;
  canvas.getContext('2d').drawImage(bitmap, 0, 0);
  const base = Math.min(bitmap.width, 1000);
  canvas.style.width = `${base * viewerZoom}px`;
  viewerCtl = { setZoom: (z) => { canvas.style.width = `${base * z}px`; } };
  frag.appendChild(canvas);
}

function renderText(bytes, frag) {
  const MAX = 2_000_000;
  const text = new TextDecoder('utf-8').decode(bytes.length > MAX ? bytes.slice(0, MAX) : bytes);
  const pre = document.createElement('pre');
  pre.className = 'text-doc';
  pre.textContent = text; // textContent, never innerHTML
  frag.appendChild(pre);
  if (bytes.length > MAX) frag.appendChild(messageEl('Preview truncated', 'Only the first 2 MB are shown.'));
}

async function renderDocx(bytes, frag, allowDownload) {
  await loadScript(MAMMOTH);
  const { value: html } = await window.mammoth.convertToHtml({ arrayBuffer: bytes.slice().buffer });
  const iframe = document.createElement('iframe');
  // No scripts can run in here (sender-controlled content), but we allow
  // same-origin so the page can size the frame and block right-click inside.
  iframe.setAttribute('sandbox', 'allow-same-origin');
  iframe.srcdoc = `<!doctype html><meta charset="utf-8"><style>
    body{font:15px/1.65 Georgia,serif;color:#161616;padding:44px 52px;max-width:760px;margin:0 auto;-webkit-user-select:none;user-select:none}
    img{max-width:100%}table{border-collapse:collapse}td,th{border:1px solid #bbb;padding:4px 8px}
    @media print{body{display:none}}</style><body>${html}</body>`;
  iframe.addEventListener('load', () => {
    try {
      const doc = iframe.contentDocument;
      iframe.style.height = `${doc.documentElement.scrollHeight + 20}px`;
      if (!allowDownload) {
        doc.addEventListener('contextmenu', blockEvent);
        doc.addEventListener('copy', blockEvent);
        doc.addEventListener('keydown', blockShortcuts);
      }
    } catch (_) { /* ignore */ }
  });
  frag.appendChild(iframe);
}

// ---------------------------------------------------------------------
// Send flow
// ---------------------------------------------------------------------

let selectedFile = null;
let viewLimit = 3;
let expiresIn = 7 * 86400;
const DOWNLOAD_COPY_SECS = 7 * 86400; // offline copy lifetime when download is allowed
let receiver = null; // resolved { username, address, public_key }

const dropzone = $('dropzone');
const fileInput = $('file-input');

dropzone.addEventListener('click', () => fileInput.click());
dropzone.addEventListener('keydown', (e) => (e.key === 'Enter' || e.key === ' ') && fileInput.click());
fileInput.addEventListener('change', () => fileInput.files.length && setSelectedFile(fileInput.files[0]));
dropzone.addEventListener('dragover', (e) => { e.preventDefault(); dropzone.classList.add('dragover'); });
dropzone.addEventListener('dragleave', () => dropzone.classList.remove('dragover'));
dropzone.addEventListener('drop', (e) => {
  e.preventDefault();
  dropzone.classList.remove('dragover');
  if (e.dataTransfer.files.length) setSelectedFile(e.dataTransfer.files[0]);
});

const ALLOWED_DOC_EXTS = ['pdf', 'doc', 'docx'];

function setSelectedFile(file) {
  const ext = (file.name.split('.').pop() || '').toLowerCase();
  if (!ALLOWED_DOC_EXTS.includes(ext)) {
    fileInput.value = '';
    alert('SafeDox only supports documents (' + ALLOWED_DOC_EXTS.join(', ') + '). Images, video and audio are not allowed.');
    return;
  }
  selectedFile = file;
  dropzone.hidden = true;
  const chip = $('file-chip');
  chip.hidden = false;
  chip.innerHTML = `
    ${fileIconHtml(file.name)}
    <div class="fc-info"><strong>${escapeHtml(file.name)}</strong><small>${formatSize(file.size)}</small></div>
    <button type="button" id="file-remove" aria-label="Remove file">${ico('x')}</button>`;
  $('file-remove').onclick = clearSelectedFile;
  updateDownloadHint();
  updateSummary();
}

function clearSelectedFile() {
  selectedFile = null;
  fileInput.value = '';
  $('file-chip').hidden = true;
  dropzone.hidden = false;
  updateDownloadHint();
  updateSummary();
}

$('view-limit-minus').addEventListener('click', () => {
  viewLimit = Math.max(1, viewLimit - 1);
  $('view-limit-count').textContent = viewLimit;
  updateSummary();
});
$('view-limit-plus').addEventListener('click', () => {
  viewLimit = Math.min(5, viewLimit + 1);
  $('view-limit-count').textContent = viewLimit;
  updateSummary();
});

function updateSummary() {
  const box = $('send-summary');
  const typed = $('receiver-input').value.trim().replace(/^@/, '');
  if (!selectedFile || !typed) { box.hidden = true; return; }
  const expiry = document.querySelector('#expiry-chips .chip.active')?.textContent || '7 days';
  const dlOn = $('allow-download').checked;
  box.hidden = false;
  box.innerHTML = `${ico('file')}<span>Sending <b>${escapeHtml(selectedFile.name)}</b> to <b>@${escapeHtml(typed)}</b></span>
    <span class="sep">·</span><span>${dlOn ? '1 view to download' : `${viewLimit} view${viewLimit === 1 ? '' : 's'}`}</span>
    <span class="sep">·</span><span>${$('allow-download').checked ? 'download allowed' : 'view only'}</span>
    ${FEATURES.expiry ? `<span class="sep">·</span><span>${dlOn ? 'offline copy valid 7 days' : `expires in ${expiry.toLowerCase()}`}</span>` : ''}`;
}

function updateDownloadHint() {
  const on = $('allow-download').checked;
  let msg = on
    ? 'On — the receiver can keep an offline copy inside SafeDox (never saved to their device\'s files) and open it without using more views.'
    : 'Off — every open uses one view; no offline copy.';
  if (!on && selectedFile && !viewKind(selectedFile.name)) {
    msg = 'This file type can’t be previewed, so turn this on or the receiver won’t be able to open it.';
  }
  $('download-hint').textContent = msg;
}
function applyDownloadRules() {
  const on = $('allow-download').checked;
  $('views-rule').hidden = on;               // download => exactly 1 view, set automatically
  $('expiry-rule').hidden = on || !FEATURES.expiry;
  $('download-rule-note').hidden = !on;
}
$('allow-download').addEventListener('change', () => { applyDownloadRules(); updateDownloadHint(); updateSummary(); });
applyDownloadRules();
$('receiver-input').addEventListener('input', () => {
  const el = $('receiver-input');
  if (el.value.startsWith('@')) el.value = el.value.replace(/^@+/, ''); // the @ is already shown as a prefix
  updateSummary();
});

document.querySelectorAll('#expiry-chips .chip').forEach((chip) =>
  chip.addEventListener('click', () => {
    document.querySelectorAll('#expiry-chips .chip').forEach((c) => c.classList.remove('active'));
    chip.classList.add('active');
    expiresIn = Number(chip.dataset.secs);
    updateSummary();
  }),
);

// Live username check
let lookupTimer = null;
$('receiver-input').addEventListener('input', () => {
  const name = $('receiver-input').value.trim().replace(/^@/, '');
  const box = $('receiver-lookup');
  receiver = null;
  clearTimeout(lookupTimer);
  if (!name) { box.className = 'lookup'; box.innerHTML = ''; return; }
  box.className = 'lookup wait';
  box.innerHTML = '<div class="spinner"></div>Looking up…';
  lookupTimer = setTimeout(async () => {
    try {
      const user = await api.getUser(name);
      if ($('receiver-input').value.trim().replace(/^@/, '') !== name) return; // stale
      receiver = user;
      box.className = 'lookup ok';
      box.innerHTML = `${ico('check')}Found <b>@${escapeHtml(user.username)}</b>`;
    } catch (e) {
      if ($('receiver-input').value.trim().replace(/^@/, '') !== name) return;
      box.className = 'lookup bad';
      box.innerHTML = `${ico('alert')}No user named “${escapeHtml(name)}”`;
    }
  }, 350);
});

$('send-button').addEventListener('click', async () => {
  const statusEl = $('send-status');
  const sendButton = $('send-button');
  const typed = $('receiver-input').value.trim().replace(/^@/, '');
  const allowDownload = $('allow-download').checked;

  if (!selectedFile) { statusEl.innerHTML = status.error('Choose a document first.'); return; }
  if (!typed) { statusEl.innerHTML = status.error('Enter the receiver’s username.'); return; }
  if (!allowDownload && !viewKind(selectedFile.name)) {
    statusEl.innerHTML = status.error('This file type can’t be previewed in SafeDox. Turn on “Allow download”, or send a PDF, image, text or .docx file.');
    return;
  }

  sendButton.disabled = true;
  try {
    statusEl.innerHTML = status.info('Finding recipient…');
    const user = receiver && receiver.username.toLowerCase() === typed.toLowerCase() ? receiver : await api.getUser(typed);

    statusEl.innerHTML = status.info('Encrypting on this device…');
    const fileBytes = new Uint8Array(await selectedFile.arrayBuffer());
    const aesKey = sdcrypto.generateAesKeyBytes();
    const wrappedKey = await sdcrypto.wrapAesKey(aesKey, user.public_key);
    const ciphertext = await sdcrypto.encryptDocument(fileBytes, aesKey);

    statusEl.innerHTML = status.info('Uploading to IPFS &amp; recording on-chain (this can take ~15 seconds)…');
    const result = await api.uploadDocument({
      ciphertext,
      wrappedKey,
      sender: identity.address,
      receiver: user.address,
      viewLimit: allowDownload ? 1 : viewLimit,
      filename: selectedFile.name,
      allowDownload,
      expiresIn: allowDownload ? DOWNLOAD_COPY_SECS : expiresIn,
    });

    statusEl.innerHTML = status.ok(
      `Document shared with <b>@${escapeHtml(user.username)}</b>. ` +
      (allowDownload
        ? 'They use 1 view to save it inside SafeDox, then can read it offline for up to 7 days.'
        : `<b>${viewLimit} view${viewLimit === 1 ? '' : 's'}</b>, expires in ${escapeHtml(document.querySelector('#expiry-chips .chip.active')?.textContent.toLowerCase() || '7 days')}.`),
    );
    toast('Document sent securely');
    clearSelectedFile();
    $('receiver-input').value = '';
    $('receiver-lookup').innerHTML = '';
    receiver = null;
  } catch (e) {
    statusEl.innerHTML = status.error(e.message);
  } finally {
    sendButton.disabled = false;
  }
});

bootstrap();


// ---------------------------------------------------------------------
// Deadlines, offline Downloads tab
// ---------------------------------------------------------------------
function fmtClock(sec) {
  sec = Math.max(0, Math.floor(sec));
  const p = (n) => String(n).padStart(2, '0');
  return `${p(Math.floor(sec / 3600))}:${p(Math.floor((sec % 3600) / 60))}:${p(sec % 60)}`;
}
/** <24h: live countdown; otherwise whole days left. */
function deadlineNote(dl) {
  if (!dl) return '';
  const left = dl - Date.now() / 1000;
  if (left <= 0) return '';
  if (left < 86400) return `<span class="cd warn" data-deadline="${dl}">⏱ ${fmtClock(left)} left</span>`;
  const days = Math.ceil(left / 86400);
  return `<span class="cd">${days} day${days === 1 ? '' : 's'} left</span>`;
}
setInterval(() => {
  document.querySelectorAll('.cd[data-deadline]').forEach((el) => {
    const left = Number(el.dataset.deadline) - Date.now() / 1000;
    el.textContent = left > 0 ? `⏱ ${fmtClock(left)} left` : 'Expired';
  });
}, 1000);

async function refreshDownloadedIds() {
  try {
    downloadedIds.clear();
    const now = Date.now() / 1000;
    for (const r of await storage.listDownloads(identity.address)) {
      if (r.deadline && now > r.deadline) await storage.deleteDownload(r.key); // access window over: remove offline copy
      else downloadedIds.add(r.doc_id);
    }
  } catch (e) { console.warn('downloads index', e); }
}

async function openDownload(r) {
  if (r.deadline && Date.now() / 1000 > r.deadline) {
    await storage.deleteDownload(r.key);
    toast('This copy has expired and was removed.');
    return loadDownloads();
  }
  try {
    const aes = await sdcrypto.unwrapAesKey(r.wrapped_key, identity.privateKeyJwk);
    const plain = await sdcrypto.decryptDocument(r.ciphertext, aes);
    await showViewer({ bytes: plain, filename: r.filename, allowDownload: false, viewsRemaining: 0, from: r.from, subText: 'Offline copy · no views used' });
  } catch (e) { toast('Could not open this copy: ' + e.message); }
}

async function loadDownloads() {
  const box = $('downloads-content');
  await refreshDownloadedIds();
  const recs = (await storage.listDownloads(identity.address)).sort((a, b) => b.saved_at - a.saved_at);
  if (!recs.length) {
    box.innerHTML = `<div class="empty-state"><div class="big">${ico('download')}</div><strong>No downloads yet</strong>Open a shared document with “Download to app” and it will appear here, ready to read offline.</div>`;
    return;
  }
  const list = document.createElement('div');
  list.className = 'doc-list';
  for (const r of recs) {
    const card = document.createElement('div');
    card.className = 'doc-card clickable';
    card.innerHTML = `${fileIconHtml(r.filename)}
      <div class="doc-info"><p class="doc-title">${escapeHtml(r.filename)}</p>
        <div class="doc-meta"><span class="from">from <b>${escapeHtml(r.from)}</b></span>${deadlineNote(r.deadline)}<span class="badge viewonly">${ico('eye')}Offline</span></div></div>
      <div class="doc-side dl-side"><button class="btn secondary sm dl-open">Open</button><button class="btn ghost sm dl-del">Delete</button></div>`;
    card.addEventListener('click', () => openDownload(r));
    card.querySelector('.dl-del').addEventListener('click', async (ev) => {
      ev.stopPropagation();
      if (!confirm('Delete this offline copy? You will not be able to open it again, and the view it used is not returned.')) return;
      await storage.deleteDownload(r.key);
      toast('Offline copy deleted');
      loadDownloads();
    });
    list.appendChild(card);
  }
  box.innerHTML = '';
  box.appendChild(list);
  hydrateIcons(box);
}
