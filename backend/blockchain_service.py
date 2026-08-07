"""
blockchain_service.py — Module 4 (Smart Contract Module), Flask/backend half.

v2: works with the relayer-pattern contract (contracts/SafeDoxContract.sol).
The backend wallet (BACKEND_WALLET_PRIVATE_KEY) is the only address allowed
to call the state-changing functions; it explicitly tells the contract which
real user (sender/receiver) each action is being performed for.
"""

import json
import os
from pathlib import Path

from web3 import Web3
from web3.middleware import geth_poa_middleware

ABI_PATH = Path(__file__).parent.parent / "contracts" / "SafeDoxContract_ABI.json"


class BlockchainService:
    def __init__(self):
        rpc_url = os.environ["SEPOLIA_RPC_URL"]
        self.contract_address = Web3.to_checksum_address(os.environ["CONTRACT_ADDRESS"])
        self.private_key = os.environ["BACKEND_WALLET_PRIVATE_KEY"]

        self.w3 = Web3(Web3.HTTPProvider(rpc_url))
        self.w3.middleware_onion.inject(geth_poa_middleware, layer=0)
        self.account = self.w3.eth.account.from_key(self.private_key)

        with open(ABI_PATH) as f:
            abi = json.load(f)
        self.contract = self.w3.eth.contract(address=self.contract_address, abi=abi)

    def _send(self, fn):
        tx = fn.build_transaction({
            "from": self.account.address,
            "nonce": self.w3.eth.get_transaction_count(self.account.address),
            "gas": 400000,
            "gasPrice": self.w3.eth.gas_price,
        })
        signed = self.w3.eth.account.sign_transaction(tx, private_key=self.private_key)
        raw_tx = getattr(signed, "raw_transaction", None) or signed.rawTransaction
        tx_hash = self.w3.eth.send_raw_transaction(raw_tx)
        receipt = self.w3.eth.wait_for_transaction_receipt(tx_hash)
        return tx_hash.hex(), receipt

    def share_document(self, cid: str, sender_address: str, receiver_address: str, views_permitted: int):
        sender_address = Web3.to_checksum_address(sender_address)
        receiver_address = Web3.to_checksum_address(receiver_address)
        fn = self.contract.functions.shareDocument(cid, sender_address, receiver_address, views_permitted)
        tx_hash, receipt = self._send(fn)
        logs = self.contract.events.DocumentShared().process_receipt(receipt)
        document_id = logs[0]["args"]["documentId"] if logs else None
        return tx_hash, document_id

    def access_document(self, document_id: int, caller_address: str):
        caller_address = Web3.to_checksum_address(caller_address)
        fn = self.contract.functions.accessDocument(document_id, caller_address)
        tx_hash, receipt = self._send(fn)
        cid = self.contract.functions.getDocument(document_id).call()[0]
        return tx_hash, cid

    def revoke_access(self, document_id: int, caller_address: str):
        caller_address = Web3.to_checksum_address(caller_address)
        fn = self.contract.functions.revokeAccess(document_id, caller_address)
        return self._send(fn)

    def list_documents_for_receiver(self, receiver_address: str):
        receiver_address = Web3.to_checksum_address(receiver_address)
        ids = self.contract.functions.getDocumentsForReceiver(receiver_address).call()
        return [self._document_dict(i) for i in ids]

    def list_documents_for_sender(self, sender_address: str):
        sender_address = Web3.to_checksum_address(sender_address)
        ids = self.contract.functions.getDocumentsForSender(sender_address).call()
        return [self._document_dict(i) for i in ids]

    def _document_dict(self, document_id: int):
        cid, sender, receiver, permitted, remaining, revoked, ts = \
            self.contract.functions.getDocument(document_id).call()
        return {
            "documentId": document_id,
            "cid": cid,
            "senderAddress": sender,
            "receiverAddress": receiver,
            "viewsPermitted": permitted,
            "viewsRemaining": remaining,
            "isRevoked": revoked,
            "timestamp": ts,
        }
