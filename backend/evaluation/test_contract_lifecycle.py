"""
Evaluation Outcome 3 — Smart-contract permission lifecycle.

Docs (Section O): deploy -> share with view limit 1 -> access once (succeeds)
-> access again (must fail "view limit") -> revoke -> all later access blocked.
Unit tests required: shareDocument, accessDocument (success), accessDocument
(over limit), revokeAccess.

This deploys the REAL compiled contract (contracts/SafeDox_bytecode.txt +
SafeDox_ABI.json) onto an in-memory Ethereum test chain, so it needs no
internet, wallet, or test ETH. Run:

    pip install web3 eth-tester py-evm pytest
    python test_contract_lifecycle.py        # prints a PASS/FAIL table
    pytest -v test_contract_lifecycle.py     # or as a normal test suite
"""

import json
from pathlib import Path

import pytest
from eth_tester import EthereumTester, PyEVMBackend
from eth_tester.exceptions import TransactionFailed
from web3 import Web3
from web3.providers.eth_tester import EthereumTesterProvider

CONTRACTS = Path(__file__).resolve().parents[2] / "contracts"
CID = "QmTestCidForSafeDoxEvaluation000000000000000000"


@pytest.fixture()
def env():
    w3 = Web3(EthereumTesterProvider(EthereumTester(PyEVMBackend())))
    deployer, relayer, alice, bob, carol, mallory = w3.eth.accounts[:6]
    abi = json.loads((CONTRACTS / "SafeDox_ABI.json").read_text())
    bytecode = (CONTRACTS / "SafeDox_bytecode.txt").read_text().strip()
    Contract = w3.eth.contract(abi=abi, bytecode=bytecode)
    tx = Contract.constructor(relayer).transact({"from": deployer})
    address = w3.eth.wait_for_transaction_receipt(tx).contractAddress
    c = w3.eth.contract(address=address, abi=abi)
    return type("Env", (), dict(w3=w3, c=c, relayer=relayer, alice=alice, bob=bob, carol=carol, mallory=mallory))


def share(env, limit=1, sender=None, receiver=None):
    sender, receiver = sender or env.alice, receiver or env.bob
    env.c.functions.shareDocument(sender, receiver, CID, limit).transact({"from": env.relayer})
    return env.c.functions.getInbox(receiver).call()[-1]


def info(env, doc_id):
    return env.c.functions.getDocumentInfo(doc_id).call()


# ---- shareDocument ------------------------------------------------------
def test_share_records_cid_parties_and_view_limit(env):
    doc_id = share(env, limit=2)
    d = info(env, doc_id)
    assert CID in d and env.alice in d and env.bob in d
    assert 2 in d  # viewLimit and viewsRemaining both start at 2
    assert env.c.functions.getInbox(env.bob).call() == [doc_id]


def test_share_rejects_bad_input(env):
    f = env.c.functions
    with pytest.raises(TransactionFailed):
        f.shareDocument(env.alice, env.bob, CID, 0).transact({"from": env.relayer})          # zero views
    with pytest.raises(TransactionFailed):
        f.shareDocument(env.alice, env.alice, CID, 1).transact({"from": env.relayer})        # self-share
    with pytest.raises(TransactionFailed):
        f.shareDocument(env.alice, env.bob, "", 1).transact({"from": env.relayer})           # empty CID


# ---- accessDocument -----------------------------------------------------
def test_access_success_decrements_view_count(env):
    doc_id = share(env, limit=2)
    assert env.c.functions.accessDocument(doc_id, env.bob).call({"from": env.relayer}) == CID  # returns the CID
    env.c.functions.accessDocument(doc_id, env.bob).transact({"from": env.relayer})
    assert env.c.functions.canAccess(doc_id, env.bob).call()          # 1 view still left
    assert 1 in info(env, doc_id)


def test_access_over_limit_is_permanently_blocked(env):
    doc_id = share(env, limit=1)
    env.c.functions.accessDocument(doc_id, env.bob).transact({"from": env.relayer})   # 1st: ok
    with pytest.raises(TransactionFailed, match="view limit exhausted"):               # 2nd: blocked
        env.c.functions.accessDocument(doc_id, env.bob).transact({"from": env.relayer})
    assert not env.c.functions.canAccess(doc_id, env.bob).call()


def test_access_is_bound_to_the_receivers_user_id(env):
    doc_id = share(env, limit=3)
    with pytest.raises(TransactionFailed, match="not the authorized receiver"):
        env.c.functions.accessDocument(doc_id, env.mallory).transact({"from": env.relayer})
    assert not env.c.functions.canAccess(doc_id, env.mallory).call()


def test_only_the_authorised_relayer_can_write(env):
    with pytest.raises(TransactionFailed, match="not the authorized relayer"):
        env.c.functions.shareDocument(env.alice, env.bob, CID, 1).transact({"from": env.mallory})
    doc_id = share(env, limit=1)
    with pytest.raises(TransactionFailed, match="not the authorized relayer"):
        env.c.functions.accessDocument(doc_id, env.bob).transact({"from": env.mallory})


# ---- revokeDocument -----------------------------------------------------
def test_revoke_blocks_all_later_access_even_with_views_left(env):
    doc_id = share(env, limit=5)
    env.c.functions.revokeDocument(doc_id, env.alice).transact({"from": env.relayer})
    assert not env.c.functions.canAccess(doc_id, env.bob).call()
    with pytest.raises(TransactionFailed, match="revoked"):
        env.c.functions.accessDocument(doc_id, env.bob).transact({"from": env.relayer})


def test_only_the_sender_can_revoke_and_only_once(env):
    doc_id = share(env, limit=2)
    with pytest.raises(TransactionFailed, match="only the sender can revoke"):
        env.c.functions.revokeDocument(doc_id, env.bob).transact({"from": env.relayer})
    env.c.functions.revokeDocument(doc_id, env.alice).transact({"from": env.relayer})
    with pytest.raises(TransactionFailed, match="already revoked"):
        env.c.functions.revokeDocument(doc_id, env.alice).transact({"from": env.relayer})


# ---- audit trail (Outcome 4 relies on this) ------------------------------
def test_events_form_a_permanent_audit_trail(env):
    doc_id = share(env, limit=2)
    env.c.functions.accessDocument(doc_id, env.bob).transact({"from": env.relayer})
    env.c.functions.revokeDocument(doc_id, env.alice).transact({"from": env.relayer})
    shared = env.c.events.DocumentShared().get_logs(from_block=0)
    accessed = env.c.events.DocumentAccessed().get_logs(from_block=0)
    revoked = env.c.events.DocumentRevoked().get_logs(from_block=0)
    assert len(shared) == 1 and shared[0]["args"]["cid"] == CID
    assert len(accessed) == 1 and accessed[0]["args"]["viewsRemaining"] == 1
    assert len(revoked) == 1


if __name__ == "__main__":
    import sys
    sys.exit(pytest.main([__file__, "-v", "--tb=short", "-p", "no:cacheprovider"]))
