// app.js — SafeDox web client UI logic.

import * as sdcrypto from './crypto.js';
import * as storage from './storage.js';
import { Api, ApiError } from './api.js';

const api = new Api('http://localhost:5000');

let identity = null; // { address, publicKeyHex, privateKeyJwk }

// ---------------------------------------------------------------------
// Bootstrap: load or create identity
// ---------------------------------------------------------------------

async function bootstrap() {
  let existing = await storage.loadIdentity();

  if (!existing) {
    const address = sdcrypto.generateAddress();
    const { publicKeyHex, privateKeyJwk } = await sdcrypto.generateIdentityKeyPair();
    existing = { address, publicKeyHex, privateKeyJwk };
    await storage.saveIdentity(existing);
  }

  identity = existing;

  try {
    await api.registerPublicKey(identity.address, identity.publicKeyHex);
  } catch (e) {
    console.error('Failed to register public key:', e);
  }

  const chip = document.getElementById('identity-chip');
  chip.textContent = shorten(identity.address);
  chip.onclick = () => {
    navigator.clipboard.writeText(identity.address);
    chip.textContent = 'Copied!';
    setTimeout(() => (chip.textContent = shorten(identity.address)), 1200);
  };

  await loadInbox();
}

function shorten(address) {
  return `${address.slice(0, 6)}…${address.slice(-4)}`;
}

// ---------------------------------------------------------------------
// Tabs
// ---------------------------------------------------------------------

document.querySelectorAll('.tab').forEach((tab) => {
  tab.addEventListener('click', () => {
    document.querySelectorAll('.tab').forEach((t) => t.classList.remove('active'));
    document.querySelectorAll('.panel').forEach((p) => p.classList.remove('active'));
    tab.classList.add('active');
    document.getElementById(`panel-${tab.dataset.tab}`).classList.add('active');
    if (tab.dataset.tab === 'inbox') loadInbox();
  });
});

// ---------------------------------------------------------------------
// Inbox
// ---------------------------------------------------------------------

async function loadInbox() {
  const container = document.getElementById('inbox-content');
  container.innerHTML = '<div class="empty-state">Loading your inbox…</div>';

  let docs;
  try {
    docs = await api.getInbox(identity.address);
  } catch (e) {
    container.innerHTML = `<div class="status-card error">Could not load inbox: ${escapeHtml(e.message)}</div>`;
    return;
  }

  if (docs.length === 0) {
    container.innerHTML =
      '<div class="empty-state">Your vault is empty.<br>Anything shared with your address will appear here.</div>';
    return;
  }

  docs.sort((a, b) => b.timestamp - a.timestamp);

  container.innerHTML = '';
  const list = document.createElement('div');
  list.className = 'doc-list';

  for (const doc of docs) {
    const status = doc.revoked ? 'revoked' : doc.views_remaining <= 0 ? 'exhausted' : 'active';
    const statusLabel = doc.revoked
      ? 'Revoked by sender'
      : doc.views_remaining <= 0
      ? 'View limit reached'
      : `${doc.views_remaining} of ${doc.view_limit} views left`;

    const card = document.createElement('div');
    card.className = `doc-card${status === 'active' ? ' clickable' : ''}`;
    card.innerHTML = `
      <div class="seal-icon ${status}">${status === 'active' ? '🔓' : '🔒'}</div>
      <div class="doc-info">
        <p class="doc-title">Document #${doc.doc_id}</p>
        <p class="doc-meta">from ${shorten(doc.sender)}</p>
      </div>
      <div class="doc-status ${status}">${statusLabel}</div>
    `;
    if (status === 'active') {
      card.addEventListener('click', () => openConfirmModal(doc));
    }
    list.appendChild(card);
  }
  container.appendChild(list);
}

// ---------------------------------------------------------------------
// View / decrypt flow
// ---------------------------------------------------------------------

function openConfirmModal(doc) {
  const backdrop = document.getElementById('view-modal');
  const body = document.getElementById('view-modal-body');

  body.innerHTML = `
    <h2>Open document #${doc.doc_id}?</h2>
    <p>This will use one of the ${doc.views_remaining} remaining views, permanently and irreversibly, as enforced by the smart contract.</p>
    <div class="modal-actions">
      <button class="secondary" id="modal-cancel">Cancel</button>
      <button class="primary" id="modal-confirm" style="flex:1">Use 1 view &amp; open</button>
    </div>
  `;
  backdrop.classList.add('open');

  document.getElementById('modal-cancel').onclick = () => backdrop.classList.remove('open');
  document.getElementById('modal-confirm').onclick = () => runAccessFlow(doc);
}

async function runAccessFlow(doc) {
  const body = document.getElementById('view-modal-body');
  body.innerHTML = `
    <div class="status-card info"><div class="spinner"></div>Verifying access, downloading &amp; decrypting…</div>
  `;

  try {
    const result = await api.accessDocument(doc.doc_id, identity.address);

    const ciphertext = sdcrypto.base64ToBytes(result.ciphertext_b64);
    const wrappedKey = sdcrypto.base64ToBytes(result.wrapped_key_b64);

    const aesKey = await sdcrypto.unwrapAesKey(wrappedKey, identity.privateKeyJwk);
    const plaintext = await sdcrypto.decryptDocument(ciphertext, aesKey);

    const filename = result.filename || `document-${doc.doc_id}`;
    const blob = new Blob([plaintext]);
    const url = URL.createObjectURL(blob);

    body.innerHTML = `
      <h2>Document unlocked</h2>
      <p>Integrity verified — the file's fingerprint matched the on-chain record. ${result.views_remaining} view(s) remaining.</p>
      <a class="primary" style="display:block;text-align:center;text-decoration:none;box-sizing:border-box" href="${url}" download="${escapeHtml(filename)}">Download ${escapeHtml(filename)}</a>
      <div style="height:10px"></div>
      <button class="secondary" style="width:100%" id="modal-close">Close</button>
    `;
    document.getElementById('modal-close').onclick = () => {
      document.getElementById('view-modal').classList.remove('open');
      loadInbox();
    };
  } catch (e) {
    const isTamper = e.message && e.message.includes('TAMPER DETECTED');
    body.innerHTML = `
      <h2>${isTamper ? 'Tamper detected — access blocked' : 'Could not open document'}</h2>
      <p>${escapeHtml(e.message)}</p>
      <button class="secondary" style="width:100%" id="modal-close">Close</button>
    `;
    document.getElementById('modal-close').onclick = () => {
      document.getElementById('view-modal').classList.remove('open');
      loadInbox();
    };
  }
}

// ---------------------------------------------------------------------
// Send flow
// ---------------------------------------------------------------------

let selectedFile = null;
let viewLimit = 3;

const dropzone = document.getElementById('dropzone');
const fileInput = document.getElementById('file-input');

dropzone.addEventListener('click', () => fileInput.click());
fileInput.addEventListener('change', () => {
  if (fileInput.files.length > 0) setSelectedFile(fileInput.files[0]);
});
dropzone.addEventListener('dragover', (e) => {
  e.preventDefault();
  dropzone.classList.add('dragover');
});
dropzone.addEventListener('dragleave', () => dropzone.classList.remove('dragover'));
dropzone.addEventListener('drop', (e) => {
  e.preventDefault();
  dropzone.classList.remove('dragover');
  if (e.dataTransfer.files.length > 0) setSelectedFile(e.dataTransfer.files[0]);
});

function setSelectedFile(file) {
  selectedFile = file;
  dropzone.textContent = `${file.name} (${(file.size / 1024).toFixed(1)} KB)`;
  dropzone.classList.add('has-file');
}

document.getElementById('view-limit-minus').addEventListener('click', () => {
  viewLimit = Math.max(1, viewLimit - 1);
  document.getElementById('view-limit-count').textContent = viewLimit;
});
document.getElementById('view-limit-plus').addEventListener('click', () => {
  viewLimit = Math.min(20, viewLimit + 1);
  document.getElementById('view-limit-count').textContent = viewLimit;
});

document.getElementById('send-button').addEventListener('click', async () => {
  const statusEl = document.getElementById('send-status');
  const receiverAddress = document.getElementById('receiver-input').value.trim();
  const sendButton = document.getElementById('send-button');

  if (!receiverAddress.startsWith('0x') || receiverAddress.length !== 42) {
    statusEl.innerHTML = `<div class="status-card error">Enter a valid receiver address (0x followed by 40 hex characters).</div>`;
    return;
  }
  if (!selectedFile) {
    statusEl.innerHTML = `<div class="status-card error">Choose a document first.</div>`;
    return;
  }

  sendButton.disabled = true;

  try {
    statusEl.innerHTML = `<div class="status-card info"><div class="spinner"></div>Looking up receiver's public key…</div>`;
    const receiverPublicKey = await api.getPublicKey(receiverAddress);

    statusEl.innerHTML = `<div class="status-card info"><div class="spinner"></div>Encrypting on this device…</div>`;
    const fileBytes = new Uint8Array(await selectedFile.arrayBuffer());
    const aesKey = sdcrypto.generateAesKeyBytes();
    const wrappedKey = await sdcrypto.wrapAesKey(aesKey, receiverPublicKey);
    const ciphertext = await sdcrypto.encryptDocument(fileBytes, aesKey);

    statusEl.innerHTML = `<div class="status-card info"><div class="spinner"></div>Uploading to IPFS &amp; recording on-chain…</div>`;
    const result = await api.uploadDocument({
      ciphertext,
      wrappedKey,
      sender: identity.address,
      receiver: receiverAddress,
      viewLimit,
      filename: selectedFile.name,
    });

    statusEl.innerHTML = `
      <div class="status-card ok">
        Document shared securely — doc #${result.doc_id}.<br>
        <span style="font-family:var(--mono);font-size:12px">CID: ${result.cid}</span>
      </div>`;

    selectedFile = null;
    dropzone.textContent = 'Click to choose a file, or drag one here';
    dropzone.classList.remove('has-file');
    document.getElementById('receiver-input').value = '';
  } catch (e) {
    statusEl.innerHTML = `<div class="status-card error">${escapeHtml(e.message)}</div>`;
  } finally {
    sendButton.disabled = false;
  }
});

// ---------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------

function escapeHtml(str) {
  const div = document.createElement('div');
  div.textContent = str;
  return div.innerHTML;
}

bootstrap();
