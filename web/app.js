// SafeDox web demo frontend.
// Identity is generated in-browser with ethers.js and stored in
// localStorage for convenience. See app.py's module docstring for the
// documented trade-off: this demo registers the private key with the
// backend too, so /view-document can decrypt server-side without any
// browser-side ECIES implementation. The mobile/ Flutter app is the
// "real" zero-trust version where the private key never leaves the device.

const API_BASE = ""; // same origin — Flask serves this page too

function $(id) { return document.getElementById(id); }

function setStatus(el, message, kind) {
  el.textContent = message;
  el.className = "status" + (kind ? " " + kind : "");
}

// ---------------------------------------------------------------------
// Identity
// ---------------------------------------------------------------------
function loadIdentity() {
  const raw = localStorage.getItem("safedox_identity");
  return raw ? JSON.parse(raw) : null;
}

function saveIdentity(identity) {
  localStorage.setItem("safedox_identity", JSON.stringify(identity));
}

function renderIdentity() {
  const identity = loadIdentity();
  if (identity) {
    $("no-identity").classList.add("hidden");
    $("has-identity").classList.remove("hidden");
    $("my-address").textContent = identity.address;
  } else {
    $("no-identity").classList.remove("hidden");
    $("has-identity").classList.add("hidden");
  }
}

async function generateIdentity() {
  const statusEl = $("identity-status");
  setStatus(statusEl, "Generating keypair...", "");
  try {
    const wallet = ethers.Wallet.createRandom();
    const identity = {
      address: wallet.address,
      publicKeyHex: wallet.publicKey.replace(/^0x/, ""),
      privateKeyHex: wallet.privateKey.replace(/^0x/, ""),
    };

    const res = await fetch(`${API_BASE}/register`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        ethereum_address: identity.address,
        public_key_hex: identity.publicKeyHex,
        private_key_hex: identity.privateKeyHex,
      }),
    });
    if (!res.ok) throw new Error(await res.text());

    saveIdentity(identity);
    renderIdentity();
    setStatus(statusEl, "Identity generated and registered", "success");
    refreshReceived();
    refreshSent();
  } catch (err) {
    setStatus(statusEl, "Error: " + err.message, "error");
  }
}

function resetIdentity() {
  localStorage.removeItem("safedox_identity");
  renderIdentity();
  $("received-list").innerHTML = "";
  $("sent-list").innerHTML = "";
}

// ---------------------------------------------------------------------
// Share
// ---------------------------------------------------------------------
async function shareDocument(evt) {
  evt.preventDefault();
  const statusEl = $("share-status");
  const identity = loadIdentity();
  if (!identity) {
    setStatus(statusEl, "Generate your identity first (Section 1).", "error");
    return;
  }

  const file = $("file-input").files[0];
  const receiver = $("receiver-input").value.trim();
  const viewLimit = $("view-limit-input").value;

  if (!file || !receiver) {
    setStatus(statusEl, "Pick a file and enter a receiver address.", "error");
    return;
  }

  setStatus(statusEl, "Encrypting and uploading...", "");

  try {
    const formData = new FormData();
    formData.append("file", file);
    formData.append("sender_address", identity.address);
    formData.append("receiver_address", receiver);
    formData.append("view_limit", viewLimit);

    const res = await fetch(`${API_BASE}/share`, { method: "POST", body: formData });
    const data = await res.json();
    if (!res.ok) throw new Error(data.error || "share failed");

    setStatus(statusEl, `Sent! documentId=${data.documentId}, tx=${data.transactionHash.slice(0, 10)}...`, "success");
    $("share-form").reset();
    $("view-limit-input").value = 3;
    refreshSent();
  } catch (err) {
    setStatus(statusEl, "Error: " + err.message, "error");
  }
}

// ---------------------------------------------------------------------
// Received documents
// ---------------------------------------------------------------------
async function refreshReceived() {
  const identity = loadIdentity();
  const list = $("received-list");
  list.innerHTML = "";
  if (!identity) return;

  const res = await fetch(`${API_BASE}/list-documents/${identity.address}`);
  const docs = await res.json();

  if (docs.length === 0) {
    list.innerHTML = "<li class='doc-meta'>No documents received yet.</li>";
    return;
  }

  docs.forEach((doc) => {
    const li = document.createElement("li");
    li.className = "doc-item";
    const accessible = !doc.isRevoked && doc.viewsRemaining > 0;
    li.innerHTML = `
      <div class="doc-meta">
        <strong>Document #${doc.documentId}</strong><br/>
        From: <code>${doc.senderAddress.slice(0, 10)}...</code><br/>
        Views left: ${doc.viewsRemaining}/${doc.viewsPermitted}
        <span class="badge ${doc.isRevoked ? "revoked" : "ok"}">${doc.isRevoked ? "REVOKED" : "ACTIVE"}</span>
      </div>
    `;
    const btn = document.createElement("button");
    btn.textContent = "View";
    btn.disabled = !accessible;
    btn.onclick = () => viewDocument(doc.documentId);
    li.appendChild(btn);
    list.appendChild(li);
  });
}

async function viewDocument(documentId) {
  const identity = loadIdentity();
  const dialog = $("viewer-dialog");
  const content = $("viewer-content");
  content.textContent = "Decrypting...";
  dialog.showModal();

  try {
    const res = await fetch(`${API_BASE}/view-document/${documentId}`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ receiver_address: identity.address }),
    });
    const data = await res.json();
    if (!res.ok) throw new Error(data.error || "view failed");

    const bytes = Uint8Array.from(atob(data.plaintext_b64), (c) => c.charCodeAt(0));
    const blob = new Blob([bytes]);
    const url = URL.createObjectURL(blob);

    content.innerHTML = "";
    const info = document.createElement("p");
    info.textContent = `Decrypted successfully (${bytes.length} bytes). Preview below if it's an image, otherwise download it.`;
    content.appendChild(info);

    const img = document.createElement("img");
    img.src = url;
    img.onerror = () => img.remove();
    content.appendChild(img);

    const downloadBtn = document.createElement("a");
    downloadBtn.href = url;
    downloadBtn.download = `safedox_document_${documentId}`;
    downloadBtn.textContent = "Download decrypted file";
    downloadBtn.style.display = "inline-block";
    downloadBtn.style.marginTop = "10px";
    content.appendChild(document.createElement("br"));
    content.appendChild(downloadBtn);

    refreshReceived();
  } catch (err) {
    content.textContent = "Error: " + err.message;
  }
}

// ---------------------------------------------------------------------
// Sent documents
// ---------------------------------------------------------------------
async function refreshSent() {
  const identity = loadIdentity();
  const list = $("sent-list");
  list.innerHTML = "";
  if (!identity) return;

  const res = await fetch(`${API_BASE}/sent-documents/${identity.address}`);
  const docs = await res.json();

  if (docs.length === 0) {
    list.innerHTML = "<li class='doc-meta'>You haven't shared anything yet.</li>";
    return;
  }

  docs.forEach((doc) => {
    const li = document.createElement("li");
    li.className = "doc-item";
    li.innerHTML = `
      <div class="doc-meta">
        <strong>Document #${doc.documentId}</strong><br/>
        To: <code>${doc.receiverAddress.slice(0, 10)}...</code><br/>
        Views left: ${doc.viewsRemaining}/${doc.viewsPermitted}
        <span class="badge ${doc.isRevoked ? "revoked" : "ok"}">${doc.isRevoked ? "REVOKED" : "ACTIVE"}</span>
      </div>
    `;
    const btn = document.createElement("button");
    btn.textContent = "Revoke";
    btn.className = "secondary";
    btn.disabled = doc.isRevoked;
    btn.onclick = () => revokeDocument(doc.documentId);
    li.appendChild(btn);
    list.appendChild(li);
  });
}

async function revokeDocument(documentId) {
  const identity = loadIdentity();
  const res = await fetch(`${API_BASE}/revoke/${documentId}`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ sender_address: identity.address, unpin_from_ipfs: false }),
  });
  const data = await res.json();
  if (!res.ok) {
    alert("Error: " + (data.error || "revoke failed"));
    return;
  }
  refreshSent();
}

// ---------------------------------------------------------------------
// Wire up
// ---------------------------------------------------------------------
document.addEventListener("DOMContentLoaded", () => {
  renderIdentity();
  refreshReceived();
  refreshSent();

  $("generate-btn").addEventListener("click", generateIdentity);
  $("reset-btn").addEventListener("click", resetIdentity);
  $("share-form").addEventListener("submit", shareDocument);
  $("refresh-received-btn").addEventListener("click", refreshReceived);
  $("refresh-sent-btn").addEventListener("click", refreshSent);
  $("close-viewer-btn").addEventListener("click", () => $("viewer-dialog").close());

  document.querySelectorAll(".copy-btn").forEach((btn) => {
    btn.addEventListener("click", () => {
      const targetId = btn.getAttribute("data-copy-target");
      navigator.clipboard.writeText($(targetId).textContent);
      btn.textContent = "Copied!";
      setTimeout(() => (btn.textContent = "Copy"), 1200);
    });
  });
});
