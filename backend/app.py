"""
app.py — SafeDox Flask backend + web frontend server.

Endpoints implement Algorithms 1-4 from the report, adapted for the
"relayer" contract pattern (see blockchain_service.py) and, for the web
demo specifically, a server-side decrypt endpoint so the whole thing works
reliably in a plain browser tonight without needing per-user wallet signing
or a hand-rolled JS crypto implementation.

⚠️ DEMO SIMPLIFICATION: /view-document decrypts on the SERVER, not in the
browser. That means for this web build, the backend briefly holds
plaintext + the AES key in memory during that one request. This is a
deliberate, documented trade-off to guarantee a working demo under time
pressure — NOT the zero-trust design described in the report (Module 6 says
decryption must happen only on the receiver's own device). If you want the
"real" version for your viva, that's exactly what the mobile/ Flutter app
(with on-device CryptoService) already implements — mention both in your
report/demo: "web build = fast working demo of the access-control +
blockchain layer; mobile build = the true zero-trust encryption design."
"""

import base64
import hashlib
import os

from dotenv import load_dotenv
load_dotenv()

from flask import Flask, request, jsonify, send_from_directory
from flask_cors import CORS

from encryption import encrypt_document, decrypt_document, pack_payload, unpack_payload
from ipfs_service import upload_to_ipfs, fetch_from_ipfs, unpin_from_ipfs
from blockchain_service import BlockchainService

WEB_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "web")

app = Flask(__name__, static_folder=WEB_DIR, static_url_path="")
CORS(app)

blockchain = BlockchainService()

# In-memory registries — reset on server restart. Fine for a demo/Phase-1
# build; swap for a real datastore before anything production-grade.
PUBLIC_KEY_REGISTRY = {}
PRIVATE_KEY_REGISTRY = {}  # DEMO ONLY — see note below.


# ---------------------------------------------------------------------------
# Static frontend
# ---------------------------------------------------------------------------
@app.get("/")
def home():
    return send_from_directory(WEB_DIR, "index.html")


@app.get("/health")
def health():
    return jsonify({"status": "ok"})


# ---------------------------------------------------------------------------
# Algorithm 1 — User Initialisation and Key Registration
# ---------------------------------------------------------------------------
@app.post("/register")
def register():
    """
    Body: { "ethereum_address": "0x...", "public_key_hex": "04ab...", "private_key_hex": "..." }

    ⚠️ DEMO SIMPLIFICATION: the web demo also stores the private key
    server-side (PRIVATE_KEY_REGISTRY) so /view-document can decrypt without
    any browser-side crypto. Real key custody must never work this way —
    the mobile app's KeyManagementService (private key stays in
    flutter_secure_storage, never transmitted) is the correct pattern.
    private_key_hex is optional; omit it if you only want the mobile app
    flow's zero-trust guarantees for a given user.
    """
    data = request.get_json(force=True)
    address = data.get("ethereum_address")
    public_key_hex = data.get("public_key_hex")
    private_key_hex = data.get("private_key_hex")

    if not address or not public_key_hex:
        return jsonify({"error": "ethereum_address and public_key_hex are required"}), 400

    PUBLIC_KEY_REGISTRY[address.lower()] = public_key_hex
    if private_key_hex:
        PRIVATE_KEY_REGISTRY[address.lower()] = private_key_hex

    return jsonify({"message": "registered", "ethereum_address": address}), 201


@app.get("/get-public-key/<address>")
def get_public_key(address):
    key = PUBLIC_KEY_REGISTRY.get(address.lower())
    if not key:
        return jsonify({"error": "unknown address, ask the receiver to register first"}), 404
    return jsonify({"ethereum_address": address, "public_key_hex": key})


# ---------------------------------------------------------------------------
# Algorithm 2 — Document Encryption and Upload
# ---------------------------------------------------------------------------
@app.post("/share")
def share():
    """
    multipart/form-data:
        file, sender_address, receiver_address, view_limit
    """
    if "file" not in request.files:
        return jsonify({"error": "file is required"}), 400

    receiver_address = request.form.get("receiver_address")
    sender_address = request.form.get("sender_address")
    view_limit = request.form.get("view_limit", type=int)

    if not receiver_address or not sender_address or not view_limit:
        return jsonify({"error": "sender_address, receiver_address, view_limit are required"}), 400

    receiver_public_key = PUBLIC_KEY_REGISTRY.get(receiver_address.lower())
    if not receiver_public_key:
        return jsonify({"error": "receiver has not registered a public key yet"}), 404

    plaintext_bytes = request.files["file"].read()

    ciphertext, wrapped_key = encrypt_document(plaintext_bytes, receiver_public_key)
    payload = pack_payload(ciphertext, wrapped_key)

    cid = upload_to_ipfs(payload, filename=request.files["file"].filename)

    tx_hash, document_id = blockchain.share_document(cid, sender_address, receiver_address, view_limit)

    return jsonify({
        "message": "document shared",
        "documentId": document_id,
        "cid": cid,
        "transactionHash": tx_hash,
    }), 201


# ---------------------------------------------------------------------------
# Algorithm 3 — Authorised Access
# ---------------------------------------------------------------------------
@app.get("/list-documents/<receiver_address>")
def list_documents(receiver_address):
    return jsonify(blockchain.list_documents_for_receiver(receiver_address))


@app.get("/sent-documents/<sender_address>")
def sent_documents(sender_address):
    return jsonify(blockchain.list_documents_for_sender(sender_address))


@app.post("/access-document/<int:document_id>")
def access_document(document_id):
    """
    Body: { "receiver_address": "0x..." }
    Returns ciphertext + wrapped key (still encrypted) — matches Algorithm 3
    Steps 4-6. Used by the mobile app, which decrypts on-device.
    """
    data = request.get_json(force=True)
    receiver_address = data.get("receiver_address")
    if not receiver_address:
        return jsonify({"error": "receiver_address is required"}), 400

    try:
        tx_hash, cid = blockchain.access_document(document_id, receiver_address)
    except Exception as exc:
        return jsonify({"error": f"access denied by smart contract: {exc}"}), 403

    payload = fetch_from_ipfs(cid)
    ciphertext, wrapped_key = unpack_payload(payload)
    computed_hash = hashlib.sha256(payload).hexdigest()

    return jsonify({
        "documentId": document_id,
        "cid": cid,
        "transactionHash": tx_hash,
        "ciphertext_b64": base64.b64encode(ciphertext).decode(),
        "wrapped_key_b64": base64.b64encode(wrapped_key).decode(),
        "sha256_of_payload": computed_hash,
    })


@app.post("/view-document/<int:document_id>")
def view_document(document_id):
    """
    ⚠️ WEB DEMO ONLY (see module docstring). Body: { "receiver_address": "0x..." }
    Does the full Algorithm 3 pipeline AND decrypts server-side, returning
    plaintext as base64 so the browser can display/download it immediately.
    """
    data = request.get_json(force=True)
    receiver_address = data.get("receiver_address")
    if not receiver_address:
        return jsonify({"error": "receiver_address is required"}), 400

    receiver_private_key = PRIVATE_KEY_REGISTRY.get(receiver_address.lower())
    if not receiver_private_key:
        return jsonify({"error": "no private key on file for this address (re-register with private_key_hex)"}), 404

    try:
        tx_hash, cid = blockchain.access_document(document_id, receiver_address)
    except Exception as exc:
        return jsonify({"error": f"access denied by smart contract: {exc}"}), 403

    payload = fetch_from_ipfs(cid)
    ciphertext, wrapped_key = unpack_payload(payload)

    try:
        plaintext = decrypt_document(ciphertext, wrapped_key, receiver_private_key)
    except Exception as exc:
        return jsonify({"error": f"decryption/integrity check failed: {exc}"}), 400

    return jsonify({
        "documentId": document_id,
        "transactionHash": tx_hash,
        "plaintext_b64": base64.b64encode(plaintext).decode(),
    })


# ---------------------------------------------------------------------------
# Algorithm 4 — Access Revocation
# ---------------------------------------------------------------------------
@app.post("/revoke/<int:document_id>")
def revoke(document_id):
    data = request.get_json(silent=True) or {}
    sender_address = data.get("sender_address")
    unpin = data.get("unpin_from_ipfs", False)

    if not sender_address:
        return jsonify({"error": "sender_address is required"}), 400

    try:
        tx_hash, _ = blockchain.revoke_access(document_id, sender_address)
    except Exception as exc:
        return jsonify({"error": f"revoke rejected by smart contract: {exc}"}), 403

    if unpin:
        doc = blockchain._document_dict(document_id)
        try:
            unpin_from_ipfs(doc["cid"])
        except Exception:
            pass

    return jsonify({"message": "access revoked", "transactionHash": tx_hash})


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000, debug=True)
