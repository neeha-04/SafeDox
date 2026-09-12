"""
app.py — SafeDox Flask backend.

This is the "lightweight coordinator" described in the docs (Section F,
Layer 2): it never sees plaintext, never generates or stores private keys,
and never decides who's allowed to see what — it just relays already-
encrypted bytes between the Flutter app, IPFS, and the SafeDox smart
contract, and enforces nothing itself (the smart contract is the sole
source of truth for access control).

Endpoints
---------
POST /api/register
    body: { "address": "0x...", "public_key": "0x..." }
    Registers/updates a user's ECC public key so others can look it up
    before encrypting a document for them.

GET /api/public_key/<address>
    Returns { "public_key": "0x..." } for a registered address.

POST /api/upload
    multipart/form-data:
        ciphertext    — file field, the AES-encrypted document
        wrapped_key   — base64 string, the ECIES-wrapped AES key
        sender        — sender's 0x address
        receiver      — receiver's 0x address
        view_limit    — integer, max number of opens allowed
    Uploads ciphertext to IPFS, records {cid, sender, receiver, view_limit}
    on-chain, and stores the wrapped key locally keyed by the new doc_id.
    Returns { "doc_id": int, "cid": str }.

GET /api/inbox/<address>
    Returns every document on-chain addressed to this address, with full
    metadata (no decrementing — this is a read-only view function).

POST /api/access
    body: { "doc_id": int, "requester": "0x..." }
    Calls accessDocument on-chain (this DOES decrement the view counter —
    only call this when the user is actually opening the document, not
    just browsing their inbox). If authorized, fetches ciphertext from
    IPFS, verifies its CID against the on-chain CID, and returns both the
    ciphertext and wrapped key for on-device decryption.
    Returns { "ciphertext_b64": str, "wrapped_key_b64": str, "views_remaining": int }.

POST /api/revoke
    body: { "doc_id": int, "requester": "0x..." }
    Sender-only: permanently revokes a document before its view limit is reached.
"""

import base64
import os

from dotenv import load_dotenv

load_dotenv()  # reads .env in this directory, if present

from flask import Flask, jsonify, request
from flask_cors import CORS

import database
import ipfs_service
from blockchain_service import BlockchainError, get_chain
from ipfs_service import IPFSError

app = Flask(__name__)
CORS(app)  # allow the Flutter app (any origin) to call this API during development

database.init_db()


def error_response(message: str, status: int = 400):
    return jsonify({"error": message}), status


@app.route("/api/health", methods=["GET"])
def health():
    return jsonify({"status": "ok", "service": "SafeDox backend"})


@app.route("/api/register", methods=["POST"])
def register():
    data = request.get_json(silent=True) or {}
    address = data.get("address")
    public_key = data.get("public_key")

    if not address or not public_key:
        return error_response("Both 'address' and 'public_key' are required")

    database.register_user(address, public_key)
    return jsonify({"status": "registered", "address": address})


@app.route("/api/auth/register", methods=["POST"])
def auth_register():
    """
    Creates a username/password account bound to an address+public_key the
    client already generated (client-side key generation is unchanged —
    this endpoint never sees or handles private key material).
    body: { "username": str, "password": str, "address": "0x...", "public_key": "0x..." }
    """
    data = request.get_json(silent=True) or {}
    username = data.get("username")
    password = data.get("password")
    address = data.get("address")
    public_key = data.get("public_key")

    if not all([username, password, address, public_key]):
        return error_response("'username', 'password', 'address', and 'public_key' are all required")

    try:
        database.create_account(username, password, address, public_key)
    except database.AuthError as e:
        return error_response(str(e), 409)

    return jsonify({"status": "account created", "username": username, "address": address})


@app.route("/api/auth/login", methods=["POST"])
def auth_login():
    """
    Verifies username/password and returns the account's address + public
    key. Does NOT return or restore a private key — see the module
    docstring in database.py for what this does and doesn't guarantee.
    body: { "username": str, "password": str }
    """
    data = request.get_json(silent=True) or {}
    username = data.get("username")
    password = data.get("password")

    if not username or not password:
        return error_response("Both 'username' and 'password' are required")

    try:
        account = database.verify_login(username, password)
    except database.AuthError as e:
        return error_response(str(e), 401)

    return jsonify({"status": "logged in", "username": username, **account})


@app.route("/api/public_key/<address>", methods=["GET"])
def get_public_key(address):
    public_key = database.get_public_key(address)
    if not public_key:
        return error_response(f"No registered public key for {address}", 404)
    return jsonify({"address": address, "public_key": public_key})


@app.route("/api/upload", methods=["POST"])
def upload():
    if "ciphertext" not in request.files:
        return error_response("Missing 'ciphertext' file field")

    ciphertext_file = request.files["ciphertext"]
    wrapped_key_b64 = request.form.get("wrapped_key")
    sender = request.form.get("sender")
    receiver = request.form.get("receiver")
    view_limit = request.form.get("view_limit")

    missing = [
        name
        for name, val in [
            ("wrapped_key", wrapped_key_b64),
            ("sender", sender),
            ("receiver", receiver),
            ("view_limit", view_limit),
        ]
        if not val
    ]
    if missing:
        return error_response(f"Missing required field(s): {', '.join(missing)}")

    try:
        view_limit = int(view_limit)
        if view_limit <= 0:
            raise ValueError
    except ValueError:
        return error_response("'view_limit' must be a positive integer")

    ciphertext_bytes = ciphertext_file.read()

    try:
        cid = ipfs_service.upload_ciphertext(ciphertext_bytes, filename=ciphertext_file.filename or "document.enc")
    except IPFSError as e:
        return error_response(f"IPFS upload failed: {e}", 502)

    try:
        chain = get_chain()
        doc_id = chain.share_document(sender=sender, receiver=receiver, cid=cid, view_limit=view_limit)
    except BlockchainError as e:
        return error_response(f"Blockchain write failed: {e}", 502)

    database.save_wrapped_key(doc_id, wrapped_key_b64, filename=ciphertext_file.filename or "")

    return jsonify({"doc_id": doc_id, "cid": cid, "view_limit": view_limit})


@app.route("/api/inbox/<address>", methods=["GET"])
def inbox(address):
    try:
        chain = get_chain()
        doc_ids = chain.get_inbox(address)
        documents = [chain.get_document_info(doc_id) for doc_id in doc_ids]
    except BlockchainError as e:
        return error_response(f"Blockchain read failed: {e}", 502)

    return jsonify({"address": address, "documents": documents})


@app.route("/api/access", methods=["POST"])
def access():
    data = request.get_json(silent=True) or {}
    doc_id = data.get("doc_id")
    requester = data.get("requester")

    if doc_id is None or not requester:
        return error_response("Both 'doc_id' and 'requester' are required")

    try:
        chain = get_chain()
        # Free (no-gas, no-state-change) checks FIRST — do not touch the
        # on-chain view counter until we've confirmed the file is actually
        # retrievable. This matters: if we decremented up front and the
        # IPFS fetch then failed (rate limiting, propagation delay, etc.),
        # the user would permanently lose a view for a document they never
        # actually got to see. Burning a real view is only acceptable once
        # we know the whole flow will succeed.
        if not chain.can_access(int(doc_id), requester):
            info = chain.get_document_info(int(doc_id))
            if info["revoked"]:
                reason = "this document has been revoked by its sender"
            elif info["views_remaining"] <= 0:
                reason = "its view limit has already been reached"
            else:
                reason = "you are not the authorized receiver"
            return error_response(f"Access denied: {reason}", 403)

        info = chain.get_document_info(int(doc_id))
        cid = info["cid"]
    except BlockchainError as e:
        return error_response(f"Blockchain read failed: {e}", 502)

    try:
        ciphertext_bytes = ipfs_service.fetch_ciphertext(cid)
    except IPFSError as e:
        # Nothing has been consumed on-chain yet at this point — safe to
        # let the user simply retry.
        return error_response(f"IPFS fetch failed (no view was consumed, safe to retry): {e}", 502)

    # Tamper-detection check (docs Section L, Step 2.3 / M, Step 10-11):
    # re-derive the CID of the bytes we just downloaded and confirm it
    # still matches what's recorded on-chain. Still before any on-chain
    # write, so still safe to retry if this ever fails spuriously.
    try:
        recomputed_cid = ipfs_service.verify_cid(ciphertext_bytes, cid)
    except IPFSError as e:
        return error_response(f"CID verification failed (no view was consumed): {e}", 502)

    if recomputed_cid != cid:
        return error_response(
            "TAMPER DETECTED: downloaded content's CID does not match the on-chain CID. "
            "Access blocked.",
            409,
        )

    wrapped = database.get_wrapped_key(int(doc_id))
    if not wrapped:
        return error_response(f"No wrapped key found locally for doc_id {doc_id}", 500)

    # Only now — once we're certain the file is retrievable, untampered,
    # and the wrapped key exists locally — do we actually spend the view.
    try:
        chain.access_document(doc_id=int(doc_id), requester=requester)
        updated_info = chain.get_document_info(int(doc_id))
    except BlockchainError as e:
        return error_response(f"Access denied: {e}", 403)

    return jsonify(
        {
            "doc_id": int(doc_id),
            "cid": cid,
            "ciphertext_b64": base64.b64encode(ciphertext_bytes).decode(),
            "wrapped_key_b64": wrapped["wrapped_key"],
            "filename": wrapped["filename"],
            "views_remaining": updated_info["views_remaining"],
        }
    )


@app.route("/api/revoke", methods=["POST"])
def revoke():
    data = request.get_json(silent=True) or {}
    doc_id = data.get("doc_id")
    requester = data.get("requester")

    if doc_id is None or not requester:
        return error_response("Both 'doc_id' and 'requester' are required")

    try:
        chain = get_chain()
        chain.revoke_document(doc_id=int(doc_id), requester=requester)
    except BlockchainError as e:
        return error_response(f"Revoke failed: {e}", 403)

    return jsonify({"status": "revoked", "doc_id": int(doc_id)})


if __name__ == "__main__":
    port = int(os.environ.get("PORT", 5000))
    app.run(host="0.0.0.0", port=port, debug=True)