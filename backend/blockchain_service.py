"""
blockchain_service.py — SafeDox Phase 3: Blockchain Governance Layer

Wraps Web3.py calls to the deployed SafeDox.sol contract on Sepolia.
The backend holds ONE funded relayer wallet (RELAYER_PRIVATE_KEY) and signs
every write transaction on behalf of whichever user's request it is
handling — see the architecture note at the top of SafeDox.sol for why.

Required environment variables (see .env.example):
    SEPOLIA_RPC_URL        — e.g. an Alchemy or Infura Sepolia endpoint
    CONTRACT_ADDRESS        — address SafeDox.sol was deployed to
    RELAYER_PRIVATE_KEY     — private key of the backend's funded wallet
"""

import functools
import json
import os
import threading
import time
from pathlib import Path

from web3 import Web3

try:
    # web3.py >= 7 renamed this middleware
    from web3.middleware import ExtraDataToPOAMiddleware as POA_MIDDLEWARE
except ImportError:  # web3.py 5.x/6.x
    from web3.middleware import geth_poa_middleware as POA_MIDDLEWARE

ABI_PATH = Path(__file__).parent.parent / "contracts" / "SafeDox_ABI.json"


class BlockchainError(Exception):
    pass


def _retry_reads(fn):
    """Free read calls are safe to repeat. Alchemy / flaky networks / VPNs / antivirus sometimes
    drop an idle keep-alive connection (SSL UNEXPECTED_EOF_WHILE_READING). Retrying with a fresh
    connection fixes it, so the user never sees that error for a one-off blip."""

    @functools.wraps(fn)
    def wrapper(self, *args, **kwargs):
        delay = 0.4
        for attempt in range(4):
            try:
                return fn(self, *args, **kwargs)
            except Exception as e:  # noqa: BLE001
                text = str(e)
                transient = any(
                    k in text for k in ("SSLError", "SSLEOF", "Max retries exceeded", "ConnectionError",
                                        "Connection aborted", "Connection reset", "ReadTimeout", "429")
                )
                if not transient or attempt == 3:
                    raise
                time.sleep(delay)
                delay *= 2
                self._reset_session()

    return wrapper


try:
    from web3.exceptions import TimeExhausted
except Exception:  # pragma: no cover
    TimeExhausted = ()


def _chain_errors(fn):
    """Turn ANY failure talking to the blockchain (RPC down, out of gas money, timeout,
    revert...) into a BlockchainError with a readable message. Without this, those
    errors escaped as raw exceptions and the user just saw "Server error (500)"."""

    @functools.wraps(fn)
    def wrapper(*args, **kwargs):
        try:
            return fn(*args, **kwargs)
        except BlockchainError:
            raise
        except TimeExhausted as e:
            raise BlockchainError("The transaction was sent but not confirmed in time. It may still complete — wait a minute and refresh.") from e
        except Exception as e:  # noqa: BLE001
            text = str(e)
            if "insufficient funds" in text.lower():
                raise BlockchainError("The SafeDox relayer wallet has run out of Sepolia ETH. Top it up from a Sepolia faucet and try again.") from e
            if "not the authorized relayer" in text or "not the trusted relayer" in text:
                raise BlockchainError(
                    "The contract at CONTRACT_ADDRESS does not recognise this RELAYER_PRIVATE_KEY wallet as its relayer. "
                    "Use the same wallet that deployed the contract, or redeploy the contract with this wallet."
                ) from e
            if "cannot share with yourself" in text:
                raise BlockchainError("You cannot send a document to yourself.") from e
            raise BlockchainError(f"Blockchain error ({type(e).__name__}): {text[:300]}") from e

    return wrapper


_TX_LOCK = threading.Lock()  # one transaction is signed/broadcast at a time (see SafeDoxChain._send)


class SafeDoxChain:
    def __init__(self):
        rpc_url = os.environ.get("SEPOLIA_RPC_URL")
        contract_address = os.environ.get("CONTRACT_ADDRESS")
        relayer_key = os.environ.get("RELAYER_PRIVATE_KEY")

        if not all([rpc_url, contract_address, relayer_key]):
            raise BlockchainError(
                "SEPOLIA_RPC_URL, CONTRACT_ADDRESS, and RELAYER_PRIVATE_KEY "
                "must all be set (see backend/.env.example)."
            )

        self._rpc_url = rpc_url
        self._connect()

        with open(ABI_PATH) as f:
            abi = json.load(f)

        self.contract = self.w3.eth.contract(
            address=Web3.to_checksum_address(contract_address), abi=abi
        )
        self.relayer_account = self.w3.eth.account.from_key(relayer_key)
        self._last_nonce = -1

    def _connect(self):
        self.w3 = Web3(Web3.HTTPProvider(self._rpc_url, request_kwargs={"timeout": 30}))
        # Sepolia is a PoA-derived testnet; this middleware handles its
        # slightly different block header format.
        self.w3.middleware_onion.inject(POA_MIDDLEWARE, layer=0)

    def _reset_session(self):
        """Open a fresh HTTPS connection pool so a dead keep-alive connection is not reused."""
        old = self.contract
        self._connect()
        self.contract = self.w3.eth.contract(address=old.address, abi=old.abi)

    # -- internal helper --------------------------------------------------

    def _send(self, fn):
        """Signs and sends a contract write transaction using the relayer wallet.

        CONCURRENCY: every user's share/open goes through the SAME relayer wallet, and every transaction
        from one wallet needs its own, strictly increasing "nonce". Without a lock, two people acting at the
        same moment read the same nonce and the second transaction fails ("nonce too low" / "replacement
        transaction underpriced") - that was the random "server error" when several users were active.
        The lock covers only choosing the nonce and broadcasting (about a second); waiting for the block
        happens outside it, so many transactions can still be mined together."""
        with _TX_LOCK:
            try:
                chain_nonce = self.w3.eth.get_transaction_count(self.relayer_account.address, "pending")
                nonce = max(chain_nonce, self._last_nonce + 1)
                # No hard-coded gas limit: web3 asks the node to simulate the call first. If the contract
                # would reject it, that simulation raises with the contract's own reason BEFORE any ETH is spent.
                tx = fn.build_transaction(
                    {
                        "from": self.relayer_account.address,
                        "nonce": nonce,
                        "gasPrice": self.w3.eth.gas_price * 5 // 4,  # +25% so it is picked up in the next block
                    }
                )
                tx["gas"] = int(tx["gas"] * 13 // 10) + 20_000  # headroom: state can change between estimate and mining
                signed = self.w3.eth.account.sign_transaction(tx, private_key=self.relayer_account.key)
                tx_hash = self.w3.eth.send_raw_transaction(signed.raw_transaction)
                self._last_nonce = nonce
            except Exception:
                self._last_nonce = -1  # unknown state: re-read the nonce from the network next time
                raise
        receipt = self.w3.eth.wait_for_transaction_receipt(tx_hash, timeout=120, poll_latency=0.5)
        if receipt.status != 1:
            h = tx_hash.hex()
            h = h if h.startswith("0x") else "0x" + h
            out_of_gas = receipt.gasUsed >= tx["gas"] * 0.99
            raise BlockchainError(
                f"Transaction reverted ({'ran out of gas' if out_of_gas else 'rejected by the contract'}, "
                f"gas used {receipt.gasUsed}/{tx['gas']}): {h}"
            )
        return receipt

    # -- public API ---------------------------------------------------------

    @staticmethod
    def _tx_hex(receipt) -> str:
        h = receipt.transactionHash.hex()
        return h if h.startswith("0x") else "0x" + h

    def share_document(self, sender: str, receiver: str, cid: str, view_limit: int) -> int:
        """Records a new shared document on-chain. Returns the assigned doc_id."""
        return self.share_document_tx(sender, receiver, cid, view_limit)[0]

    @_chain_errors
    def share_document_tx(self, sender: str, receiver: str, cid: str, view_limit: int) -> tuple[int, str]:
        """Like share_document, but also returns the transaction hash (for the public audit trail)."""
        fn = self.contract.functions.shareDocument(
            Web3.to_checksum_address(sender),
            Web3.to_checksum_address(receiver),
            cid,
            int(view_limit),
        )
        receipt = self._send(fn)
        event = self.contract.events.DocumentShared().process_receipt(receipt)
        if not event:
            raise BlockchainError("DocumentShared event not found in receipt")
        return event[0]["args"]["docId"], self._tx_hex(receipt)

    def access_document(self, doc_id: int, requester: str) -> str:
        self.access_document_tx(doc_id, requester)
        return self.get_document_info(doc_id)["cid"]

    @_chain_errors
    def access_document_tx(self, doc_id: int, requester: str) -> tuple[str, int]:
        """Same as access_document, but also returns the transaction hash that spent the view.

        Authorizes one view and decrements the on-chain counter.
        Returns the CID to fetch from IPFS if access is granted; raises
        BlockchainError (revert) if revoked/exhausted/unauthorized.
        """
        fn = self.contract.functions.accessDocument(int(doc_id), Web3.to_checksum_address(requester))
        receipt = self._send(fn)
        event = self.contract.events.DocumentAccessed().process_receipt(receipt)
        if not event:
            raise BlockchainError("DocumentAccessed event not found in receipt")
        return self._tx_hex(receipt), int(event[0]["args"]["viewsRemaining"])

    @_chain_errors
    def revoke_document(self, doc_id: int, requester: str) -> None:
        fn = self.contract.functions.revokeDocument(int(doc_id), Web3.to_checksum_address(requester))
        self._send(fn)

    @_chain_errors
    @_retry_reads
    def get_inbox(self, receiver: str) -> list[int]:
        """Free (no gas) read of every doc_id addressed to `receiver`."""
        return list(self.contract.functions.getInbox(Web3.to_checksum_address(receiver)).call())

    @_chain_errors
    @_retry_reads
    def get_document_info(self, doc_id: int) -> dict:
        """Free (no gas) read of a document's full on-chain metadata."""
        cid, sender, receiver, view_limit, views_remaining, revoked, timestamp = (
            self.contract.functions.getDocumentInfo(int(doc_id)).call()
        )
        return {
            "doc_id": doc_id,
            "cid": cid,
            "sender": sender,
            "receiver": receiver,
            "view_limit": view_limit,
            "views_remaining": views_remaining,
            "revoked": revoked,
            "timestamp": timestamp,
        }

    @_chain_errors
    @_retry_reads
    def can_access(self, doc_id: int, requester: str) -> bool:
        return bool(
            self.contract.functions.canAccess(int(doc_id), Web3.to_checksum_address(requester)).call()
        )


# Lazily-initialized singleton so importing this module doesn't require
# env vars to already be set (useful for running app.py's other routes
# / tests without a live RPC connection).
_chain_instance: SafeDoxChain | None = None


_chain_lock = threading.Lock()


def get_chain() -> SafeDoxChain:
    global _chain_instance
    if _chain_instance is None:
        with _chain_lock:  # concurrent first requests must not each build (and half-import) their own
            if _chain_instance is None:
                _chain_instance = SafeDoxChain()
    return _chain_instance
