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
import sys
import threading
import time
import webbrowser
from concurrent.futures import ThreadPoolExecutor

from dotenv import load_dotenv

load_dotenv()  # reads .env in this directory, if present

from pathlib import Path

from flask import Flask, Response, jsonify, redirect, request, send_from_directory
from flask_cors import CORS

import database
import ipfs_service
from blockchain_service import BlockchainError, get_chain
from ipfs_service import IPFSError

# Several crypto libraries (eth-hash, coincurve/eth-keys, eth-abi, eth-account, eciespy) import parts of
# themselves lazily on first use. With gunicorn's worker threads, simultaneous first requests (the Inbox
# and Sent pages fire several at once) can race and see a half-imported module, e.g.
#   "module 'eth_hash.backends.pycryptodome' does not have 'backend' attribute"
#   "partially initialized module 'coincurve' has no attribute 'keys'"
# Exercise every one of them once, here, in a single thread, before any request is served.
def _warm_up_crypto():
    from eth_hash.auto import keccak
    keccak(b"")
    import coincurve
    import coincurve.keys  # noqa: F401
    from eth_keys import keys as eth_keys
    pk = eth_keys.PrivateKey(b"\x01" * 32)
    pk.public_key.to_address()
    pk.sign_msg(b"warmup").recover_public_key_from_msg(b"warmup")
    from eth_abi import encode as abi_encode, decode as abi_decode
    abi_decode(["uint256", "address", "string"],
               abi_encode(["uint256", "address", "string"], [1, "0x" + "00" * 20, "x"]))
    from eth_account import Account
    from eth_account.messages import encode_defunct
    acct = Account.from_key(b"\x01" * 32)
    acct.sign_message(encode_defunct(text="warmup"))
    acct.sign_transaction({"to": "0x" + "00" * 20, "value": 0, "gas": 21000, "gasPrice": 1,
                           "nonce": 0, "chainId": 11155111, "data": b""})
    from ecies import encrypt as _enc, decrypt as _dec
    from ecies.utils import generate_eth_key
    k = generate_eth_key()
    _dec(k.to_hex(), _enc(k.public_key.to_hex(), b"warmup"))
    import encryption  # noqa: F401
    try:
        get_chain()  # builds the Web3 client + contract object (no network call)
    except Exception:
        pass  # env vars missing: the routes report that properly


try:
    _warm_up_crypto()
except Exception as _e:  # never block startup on a warm-up
    print(f"[warn] crypto warm-up failed: {_e}")

# Bump when the web client needs newer backend routes. The page compares this
# against its own expected value and warns if the server is out of date.
API_VERSION = 9

WEB_DIR = Path(__file__).parent.parent / "web"

app = Flask(__name__, static_folder=str(WEB_DIR), static_url_path="")
CORS(app)  # still allows the Flutter app (a different origin) to call this API


@app.route("/")
def serve_frontend():
    """Serves web/index.html — the backend now hosts the frontend too,
    so the whole site is one deployment on one origin (no CORS needed
    between them; the Flutter app still calls the /api/* routes as before)."""
    return send_from_directory(app.static_folder, "index.html")

database.init_db()


@app.route("/manifest.webmanifest")
def manifest():
    """Served with the right MIME type (some Windows setups guess wrong)."""
    resp = send_from_directory(app.static_folder, "manifest.webmanifest", mimetype="application/manifest+json")
    resp.headers["Cache-Control"] = "no-cache"
    return resp


@app.route("/sw.js")
def service_worker():
    """The service worker must be served from the site root, uncached."""
    resp = send_from_directory(app.static_folder, "sw.js", mimetype="text/javascript")
    resp.headers["Cache-Control"] = "no-cache"
    resp.headers["Service-Worker-Allowed"] = "/"
    return resp


# ---------------------------------------------------------------------------
# App downloads. The Android APK is built by .github/workflows/build-apk.yml and
# committed to backend/downloads/SafeDox.apk, so every deploy serves the latest one.
# Optional: set APK_URL (e.g. a GitHub Releases link) to redirect instead.
# ---------------------------------------------------------------------------
DOWNLOADS_DIR = Path(__file__).parent / "downloads"
APK_NAME = "SafeDox.apk"


@app.route("/download")
def download_page():
    """Landing page: detects phone vs laptop and offers the right install option."""
    resp = send_from_directory(app.static_folder, "download.html")
    resp.headers["Cache-Control"] = "no-cache"
    return resp


@app.route("/downloads/" + APK_NAME)
def download_apk():
    apk = DOWNLOADS_DIR / APK_NAME
    if apk.exists():
        return send_from_directory(
            DOWNLOADS_DIR, APK_NAME, as_attachment=True, download_name=APK_NAME,
            mimetype="application/vnd.android.package-archive",
        )
    external = os.environ.get("APK_URL")
    if external:
        return redirect(external, code=302)
    return error_response("The Android app has not been built yet. Run the 'Build Android APK' workflow on GitHub.", 404)


@app.route("/download/qr.svg")
def download_qr():
    """QR code of this site's /download page, so a laptop visitor can scan it with their phone."""
    import io

    import segno

    proto = (request.headers.get("X-Forwarded-Proto", request.scheme) or "https").split(",")[0].strip()
    if proto not in ("http", "https"):
        proto = "https"
    url = f"{proto}://{request.host}/download"
    buf = io.BytesIO()
    segno.make(url, error="m").save(buf, kind="svg", scale=6, border=2, dark="#0e1424", light="#ffffff", xmldecl=False)
    resp = Response(buf.getvalue(), mimetype="image/svg+xml")
    resp.headers["Cache-Control"] = "public, max-age=3600"
    return resp


@app.route("/api/app_info", methods=["GET"])
def app_info():
    apk = DOWNLOADS_DIR / APK_NAME
    info = {"apk_available": apk.exists() or bool(os.environ.get("APK_URL"))}
    if apk.exists():
        st = apk.stat()
        info["apk_size_mb"] = round(st.st_size / (1024 * 1024), 1)
        info["apk_updated"] = int(st.st_mtime)
    return jsonify(info)


@app.after_request
def add_headers(resp: Response):
    """No-cache on the web client files (the browser still revalidates with
    ETags, so it's cheap) — updates apply on a normal refresh, no more
    Ctrl+Shift+R. Plus a few standard hardening headers."""
    if not request.path.startswith("/api/"):
        resp.headers.setdefault("Cache-Control", "no-cache")
    resp.headers.setdefault("X-Content-Type-Options", "nosniff")
    resp.headers.setdefault("Referrer-Policy", "no-referrer")
    resp.headers.setdefault("X-Frame-Options", "DENY")
    return resp


def error_response(message: str, status: int = 400):
    return jsonify({"error": message}), status


def explain_exception(e: Exception) -> tuple[str, int]:
    """Turn a raw exception (usually from web3 / the RPC / IPFS) into a message a
    human can act on. Returns (message, http_status)."""
    text = f"{type(e).__name__}: {e}"
    low = text.lower()
    if "insufficient funds" in low:
        return ("The relayer wallet is out of Sepolia ETH, so the on-chain transaction can't be sent. "
                "Top it up from a Sepolia faucet (address = the key in RELAYER_PRIVATE_KEY). "
                "No view was consumed.", 502)
    if "429" in low or "too many requests" in low or "rate limit" in low or "compute units" in low:
        return ("The Sepolia RPC provider (Alchemy) is rate-limiting requests. Wait a minute and retry.", 502)
    if "nonce too low" in low or "underpriced" in low or "already known" in low:
        return ("A previous transaction is still pending (nonce clash). Wait ~30 seconds and retry.", 502)
    if isinstance(e, (TimeoutError,)) or "timeexhausted" in low or "timed out" in low:
        return ("The blockchain took too long to respond. Retry in a moment; check your inbox "
                "to see whether a view was used.", 504)
    if "connection" in low or "max retries" in low or "name resolution" in low:
        return ("Could not reach the Sepolia RPC / IPFS network. Check your internet connection and the "
                "SEPOLIA_RPC_URL in backend/.env.", 502)
    return (f"Unexpected server error: {text}", 500)


@app.errorhandler(Exception)
def handle_unexpected(e: Exception):
    """Never return a bare HTML 500 for API calls: log the traceback in the terminal
    AND send the real reason to the browser as JSON."""
    from werkzeug.exceptions import HTTPException

    if isinstance(e, HTTPException):
        return e
    import traceback

    traceback.print_exc()
    if request.path.startswith("/api/"):
        msg, status = explain_exception(e)
        return error_response(msg, status)
    return "Internal server error", 500


@app.route("/api/health", methods=["GET"])
def health():
    return jsonify({"status": "ok", "service": "SafeDox backend", "api_version": API_VERSION, "database": "postgres" if database.USE_PG else "sqlite (temporary on free hosting)"})


@app.route("/api/register", methods=["POST"])
def register():
    data = request.get_json(silent=True) or {}
    address = data.get("address")
    public_key = data.get("public_key")

    if not address or not public_key:
        return error_response("Both 'address' and 'public_key' are required")

    try:
        database.register_user(address, public_key)
    except database.AuthError as e:
        return error_response(str(e), 403)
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
    key_backup = data.get("key_backup")

    if not all([username, password, address, public_key]):
        return error_response("'username', 'password', 'address', and 'public_key' are all required")

    try:
        database.create_account(username, password, address, public_key, key_backup)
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


@app.route("/api/auth/rekey", methods=["POST"])
def auth_rekey():
    """New device login: verify the password, then attach a freshly
    generated public key to the SAME permanent address.
    body: { "username": str, "password": str, "public_key": "0x..." }"""
    data = request.get_json(silent=True) or {}
    username = data.get("username")
    password = data.get("password")
    public_key = data.get("public_key")
    if not all([username, password, public_key]):
        return error_response("'username', 'password' and 'public_key' are required")
    try:
        account = database.rekey_account(username, password, public_key)
    except database.AuthError as e:
        return error_response(str(e), 401)
    return jsonify({"status": "rekeyed", "username": username, **account})


@app.route("/api/auth/change_password", methods=["POST"])
def auth_change_password():
    """body: { "username", "old_password", "new_password", "key_backup"? }"""
    data = request.get_json(silent=True) or {}
    if not all([data.get("username"), data.get("old_password"), data.get("new_password")]):
        return error_response("'username', 'old_password' and 'new_password' are required")
    try:
        database.change_password(data["username"], data["old_password"], data["new_password"], data.get("key_backup"))
    except database.AuthError as e:
        return error_response(str(e), 401 if "Incorrect" in str(e) else 400)
    return jsonify({"status": "password changed"})


@app.route("/api/auth/backup", methods=["POST"])
def auth_backup():
    """Stores a password-encrypted copy of the user's private key (the blob
    is encrypted in the browser; the server cannot read it).
    body: { "username", "password", "key_backup" }"""
    data = request.get_json(silent=True) or {}
    if not all([data.get("username"), data.get("password"), data.get("key_backup")]):
        return error_response("'username', 'password' and 'key_backup' are required")
    try:
        database.set_key_backup(data["username"], data["password"], data["key_backup"])
    except database.AuthError as e:
        return error_response(str(e), 401)
    return jsonify({"status": "backed up"})


@app.route("/api/user/<username>", methods=["GET"])
def get_user(username):
    """Resolve a username to its permanent address + public key, so people
    send to 'alice' instead of a 0x address."""
    user = database.get_user_by_username(username)
    if not user:
        return error_response(f"No user named '{username}'", 404)
    return jsonify(user)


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
    # View-only is the default. Download is allowed only if the sender
    # explicitly sends allow_download=true.
    allow_download = request.form.get("allow_download", "false").lower() == "true"

    try:
        expires_in = int(request.form.get("expires_in") or 0)
    except ValueError:
        return error_response("'expires_in' must be a number of seconds")
    # Sharing rules: with download on, the receiver spends exactly 1 view to save an offline
    # copy that lives up to 7 days. Otherwise views are 1-5 and expiry is 24h-7d (never is not allowed).
    if allow_download:
        expires_in = 7 * 86400
        if request.form.get("view_limit") is not None:
            view_limit = "1"
    else:
        expires_in = 7 * 86400 if expires_in <= 0 else min(max(expires_in, 86400), 7 * 86400)
    expires_at = int(time.time()) + expires_in

    # Usernames are accepted in place of addresses.
    if not receiver and request.form.get("receiver_username"):
        user = database.get_user_by_username(request.form["receiver_username"])
        if not user:
            return error_response(f"No user named '{request.form['receiver_username']}'", 404)
        receiver = user["address"]
    if not sender and request.form.get("sender_username"):
        user = database.get_user_by_username(request.form["sender_username"])
        if not user:
            return error_response("Unknown sender", 404)
        sender = user["address"]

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
        if view_limit <= 0 or view_limit > 5:
            raise ValueError
    except ValueError:
        return error_response("'view_limit' must be a whole number from 1 to 5")

    ext = os.path.splitext(ciphertext_file.filename or "")[1].lstrip(".").lower()
    if ext not in {"pdf", "doc", "docx"}:
        return error_response("Only PDF and Word (.doc, .docx) documents can be sent.", 415)

    ciphertext_bytes = ciphertext_file.read()
    _log_upload_evidence(ciphertext_bytes, ciphertext_file.filename)

    try:
        cid = ipfs_service.upload_ciphertext(ciphertext_bytes, filename=ciphertext_file.filename or "document.enc")
    except IPFSError as e:
        return error_response(f"IPFS upload failed: {e}", 502)

    try:
        chain = get_chain()
        if hasattr(chain, "share_document_tx"):
            doc_id, share_tx = chain.share_document_tx(sender=sender, receiver=receiver, cid=cid, view_limit=view_limit)
        else:  # older chain wrapper without tx hashes
            doc_id, share_tx = chain.share_document(sender=sender, receiver=receiver, cid=cid, view_limit=view_limit), None
        _inbox_cache.pop(receiver.lower(), None)
    except BlockchainError as e:
        return error_response(f"Blockchain write failed: {e}", 502)

    database.save_wrapped_key(
        doc_id, wrapped_key_b64, filename=ciphertext_file.filename or "", allow_download=allow_download,
        sender=sender, receiver=receiver, expires_at=expires_at,
        wrap_pubkey=database.get_public_key(receiver), share_tx=share_tx,
    )

    return jsonify({"doc_id": doc_id, "cid": cid, "view_limit": view_limit, "allow_download": allow_download,
                    "expires_at": expires_at, "tx_hash": share_tx})


# Short-lived in-memory cache. Every chain read is a network round-trip to the
# RPC node (often 1-3 s on a free Sepolia endpoint), so repeated page loads
# were slow. Document info changes only on access/revoke, and we drop the
# affected entries whenever WE change something, so 20 s of staleness at most
# applies to changes made elsewhere. Access checks always read fresh.
_CACHE_TTL = 20
_info_cache: dict = {}
_inbox_cache: dict = {}


def _cached_info(chain, doc_id):
    hit = _info_cache.get(doc_id)
    if hit and time.time() - hit[0] < _CACHE_TTL:
        return dict(hit[1])
    info = chain.get_document_info(doc_id)
    _info_cache[doc_id] = (time.time(), info)
    return dict(info)


def _cached_inbox(chain, address):
    key = address.lower()
    hit = _inbox_cache.get(key)
    if hit and time.time() - hit[0] < _CACHE_TTL:
        return list(hit[1])
    ids = chain.get_inbox(address)
    _inbox_cache[key] = (time.time(), ids)
    return list(ids)


_backfill_done = False


def _backfill_parties(chain) -> None:
    """Older rows have no sender/receiver, so those documents were missing from the Sent
    tab. The contract knows both parties, so read them back once and fill the gaps."""
    global _backfill_done
    if _backfill_done:
        return
    ok = True
    for doc_id in database.docs_missing_sender():
        try:
            info = chain.get_document_info(doc_id)
            database.set_parties(doc_id, info["sender"], info["receiver"])
        except Exception:
            ok = False  # try again next time (e.g. RPC hiccup)
    _backfill_done = ok


def _warm_up():
    """Opens the RPC connection at startup so the first page load isn't the one paying for it."""
    try:
        _backfill_parties(get_chain())
    except Exception:
        pass  # surfaces properly on the first real request


threading.Thread(target=_warm_up, daemon=True).start()


def _log_upload_evidence(data: bytes, filename: str | None) -> None:
    """Evaluation Outcome 1 ("inspect Flask request payloads"): when
    SAFEDOX_LOG_UPLOADS=1, print what Flask actually received for each
    upload - size, byte entropy and the first bytes - so it can be shown
    that the payload is indecipherable ciphertext. Metadata only: it never
    logs file contents. Off by default."""
    if os.environ.get("SAFEDOX_LOG_UPLOADS") != "1":
        return
    import math
    from collections import Counter
    n = len(data)
    entropy = -sum(c / n * math.log2(c / n) for c in Counter(data).values()) if n else 0.0
    print(f"[evidence] upload '{filename}': {n} bytes | entropy {entropy:.3f} bits/byte (8.0 = random) | first 16 bytes: {data[:16].hex()}", flush=True)


def _read_docs(chain, doc_ids):
    """Reads on-chain info for many documents in parallel. Each read is a
    network round-trip to the RPC node, so doing them one by one made the
    inbox crawl."""
    if not doc_ids:
        return []
    with ThreadPoolExecutor(max_workers=min(8, len(doc_ids))) as pool:
        return list(pool.map(lambda i: _cached_info(chain, i), doc_ids))


@app.route("/api/sent/<address>", methods=["GET"])
def sent(address):
    """Documents this address has sent, with live on-chain status."""
    try:
        _backfill_parties(get_chain())  # recover Sent history for documents sent before it was tracked
    except Exception:
        pass
    doc_ids = database.get_sent_doc_ids(address)
    try:
        documents = _read_docs(get_chain(), doc_ids)
    except BlockchainError as e:
        return error_response(f"Blockchain read failed: {e}", 502)
    names = database.usernames_for_addresses([d["receiver"] for d in documents])
    meta = database.get_doc_meta(doc_ids)
    for d in documents:
        d["receiver_username"] = names.get(d["receiver"].lower())
        m = meta.get(d["doc_id"], {})
        d["filename"] = m.get("filename", "")
        d["allow_download"] = m.get("allow_download", False)
        d["expires_at"] = m.get("expires_at")
        d["erased"] = m.get("erased", False)
    return jsonify({"address": address, "documents": documents})


@app.route("/api/inbox/<address>", methods=["GET"])
def inbox(address):
    try:
        chain = get_chain()
        doc_ids = _cached_inbox(chain, address)
        hidden = database.hidden_doc_ids(address)  # documents this receiver deleted from their inbox
        doc_ids = [i for i in doc_ids if i not in hidden]
        documents = _read_docs(chain, doc_ids)
    except BlockchainError as e:
        return error_response(f"Blockchain read failed: {e}", 502)

    names = database.usernames_for_addresses([d["sender"] for d in documents])
    meta = database.get_doc_meta([d["doc_id"] for d in documents])
    current_key = database.get_public_key(address)
    for d in documents:
        wp = meta.get(d["doc_id"], {}).get("wrap_pubkey")
        # None = unknown (older document) -> treated as fine; False = locked to a key this user no longer has
        d["key_ok"] = None if not wp or not current_key else (wp == current_key)
        d["sender_username"] = names.get(d["sender"].lower())
        m = meta.get(d["doc_id"], {})
        d["filename"] = m.get("filename", "")
        d["allow_download"] = m.get("allow_download", False)
        d["expires_at"] = m.get("expires_at")
        d["erased"] = m.get("erased", False)

    return jsonify({"address": address, "documents": documents})


@app.route("/api/access", methods=["POST"])
def access():
    data = request.get_json(silent=True) or {}
    doc_id = data.get("doc_id")
    requester = data.get("requester")

    if doc_id is None or not requester:
        return error_response("Both 'doc_id' and 'requester' are required")

    # Expiry is enforced by this server (not by the contract): refuse before
    # touching the chain, so no view is consumed.
    early = database.get_wrapped_key(int(doc_id))
    if early and early.get("erased"):
        return error_response("This file was erased from IPFS by the sender (right to erasure). The on-chain record remains.", 410)
    if early and early.get("expires_at") and time.time() > early["expires_at"]:
        return error_response("Access denied: the access window for this document has ended (5 days after sharing, or the sender's expiry).", 403)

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
                reason = "View limit reached — this document is permanently locked"
            else:
                reason = "you are not the authorized receiver"
            return error_response(f"Access denied: {reason}", 403)

        info = chain.get_document_info(int(doc_id))
        cid = info["cid"]
    except BlockchainError as e:
        return error_response(f"Blockchain read failed: {e}", 502)
    except Exception as e:  # web3 / RPC errors that aren't BlockchainError
        import traceback

        traceback.print_exc()
        msg, status = explain_exception(e)
        return error_response(f"Blockchain read failed (no view was consumed): {msg}", status)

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
        if hasattr(chain, "access_document_tx"):
            _, access_tx = chain.access_document_tx(doc_id=int(doc_id), requester=requester)
        else:
            chain.access_document(doc_id=int(doc_id), requester=requester)
            access_tx = None
        _info_cache.pop(int(doc_id), None)
        updated_info = chain.get_document_info(int(doc_id))
        database.add_access(int(doc_id), access_tx, updated_info["views_remaining"])
    except BlockchainError as e:
        return error_response(f"Access denied: {e}", 403)
    except Exception as e:
        import traceback

        traceback.print_exc()
        msg, status = explain_exception(e)
        return error_response(f"Could not record the view on-chain: {msg}", status)

    return jsonify(
        {
            "doc_id": int(doc_id),
            "cid": cid,
            "ciphertext_b64": base64.b64encode(ciphertext_bytes).decode(),
            "wrapped_key_b64": wrapped["wrapped_key"],
            "filename": wrapped["filename"],
            "allow_download": wrapped["allow_download"],
            "views_remaining": updated_info["views_remaining"],
        }
    )


@app.route("/api/history/<int:doc_id>", methods=["GET"])
def history(doc_id):
    """The audit trail for one document: the shareDocument transaction and every
    recorded open (each one a transaction on Ethereum Sepolia)."""
    return jsonify(database.get_history(doc_id))


@app.route("/api/config", methods=["GET"])
def config():
    """Public chain info so the UI can link to the block explorer."""
    return jsonify({
        "network": "Ethereum Sepolia Testnet",
        "explorer": "https://sepolia.etherscan.io",
        "contract_address": os.environ.get("CONTRACT_ADDRESS") or None,
    })


@app.route("/api/erase", methods=["POST"])
def erase():
    """Right to erasure (docs: Expected Outcome 4). The SENDER unpins the
    encrypted file from Pinata so it stops being available on IPFS. The
    on-chain record (CID, parties, view history) is deliberately untouched:
    that is the audit trail.
    body: { "doc_id": int, "requester": "0x..." }"""
    data = request.get_json(silent=True) or {}
    doc_id = data.get("doc_id")
    requester = data.get("requester")
    if doc_id is None or not requester:
        return error_response("'doc_id' and 'requester' are required")
    try:
        chain = get_chain()
        info = chain.get_document_info(int(doc_id))
    except BlockchainError as e:
        return error_response(f"Blockchain read failed: {e}", 502)
    if info["sender"].lower() != requester.lower():
        return error_response("Only the sender can erase this document", 403)

    existing = database.get_wrapped_key(int(doc_id))
    if existing and existing.get("erased"):
        return jsonify({"status": "already erased", "doc_id": int(doc_id), "cid": info["cid"]})
    try:
        ipfs_service.unpin(info["cid"])
    except ipfs_service.IPFSError as e:
        return error_response(f"Could not unpin from IPFS: {e}", 502)
    database.mark_erased(int(doc_id))
    _info_cache.pop(int(doc_id), None)
    return jsonify({
        "status": "erased",
        "doc_id": int(doc_id),
        "cid": info["cid"],
        "note": "File unpinned from IPFS. The on-chain record is unchanged.",
    })


@app.route("/api/inbox/delete", methods=["POST"])
def inbox_delete():
    """RECEIVER removes a document from their own inbox. Only the on-chain receiver may do this.
    The blockchain record and the sender's Sent list are untouched.
    body: { "doc_id": int, "requester": "0x..." }"""
    data = request.get_json(silent=True) or {}
    doc_id = data.get("doc_id")
    requester = data.get("requester")
    if doc_id is None or not requester:
        return error_response("'doc_id' and 'requester' are required")
    try:
        info = get_chain().get_document_info(int(doc_id))
    except BlockchainError as e:
        return error_response(f"Blockchain read failed: {e}", 502)
    if info["receiver"].lower() != requester.lower():
        return error_response("Only the receiver can delete this from their inbox", 403)
    database.hide_for_receiver(int(doc_id), requester)
    return jsonify({"status": "deleted", "doc_id": int(doc_id)})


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
        _info_cache.pop(int(doc_id), None)
    except BlockchainError as e:
        return error_response(f"Revoke failed: {e}", 403)

    return jsonify({"status": "revoked", "doc_id": int(doc_id)})


def _find_chrome():
    """Returns a path to Chrome if we can find one, else None."""
    candidates = []
    if sys.platform.startswith("win"):
        for base in (os.environ.get("PROGRAMFILES"), os.environ.get("PROGRAMFILES(X86)"), os.environ.get("LOCALAPPDATA")):
            if base:
                candidates.append(os.path.join(base, "Google", "Chrome", "Application", "chrome.exe"))
    elif sys.platform == "darwin":
        candidates.append("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
    else:
        candidates += ["/usr/bin/google-chrome", "/usr/bin/google-chrome-stable", "/usr/bin/chromium", "/usr/bin/chromium-browser"]
    return next((c for c in candidates if os.path.exists(c)), None)


def open_in_chrome(url: str) -> None:
    """Opens `url` in Chrome; falls back to the default browser if Chrome
    isn't installed in a standard location."""
    chrome = _find_chrome()
    if chrome:
        webbrowser.register("safedox-chrome", None, webbrowser.BackgroundBrowser(chrome))
        if webbrowser.get("safedox-chrome").open(url):
            return
    webbrowser.open(url)


if __name__ == "__main__":
    port = int(os.environ.get("PORT", 5000))
    debug = os.environ.get("FLASK_DEBUG", "0") == "1"

    # Open the site automatically for local runs. Skipped when:
    #  - running on a host like Render (PORT is injected there, and gunicorn
    #    never runs this block anyway), or NO_BROWSER=1 is set;
    #  - this is the Flask debug reloader's parent process (so you don't
    #    get two tabs on every code change).
    if os.environ.get("NO_BROWSER") != "1" and (not debug or os.environ.get("WERKZEUG_RUN_MAIN") == "true"):
        threading.Timer(1.2, open_in_chrome, args=(f"http://localhost:{port}",)).start()

    print(f"SafeDox backend (API v{API_VERSION}) starting on http://localhost:{port}")
    app.run(host="0.0.0.0", port=port, debug=debug)
