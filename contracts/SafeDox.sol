// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/// @title SafeDox
/// @notice Records IPFS CIDs for shared documents and enforces view-count
///         based access control. Deployed on Ethereum Sepolia testnet.
///
/// ARCHITECTURE NOTE (see Project Documentation, Section F):
/// All state-changing calls (shareDocument, accessDocument, revokeDocument)
/// are restricted to a single "relayer" address — the Flask backend's
/// funded Sepolia wallet. This lets end users interact with SafeDox without
/// needing their own funded wallet to pay gas. Sender/receiver identity is
/// still tracked using real Ethereum addresses passed as parameters; the
/// backend authenticates users off-chain (see backend/app.py) before
/// relaying a call on their behalf. Read-only view functions are open to
/// everyone and cost no gas, so the Flutter app can also query state
/// directly via web3dart if desired.
contract SafeDox {
    address public owner;      // deployer
    address public relayer;    // backend's funded wallet, authorized to write

    struct Document {
        string cid;             // IPFS content identifier (ciphertext fingerprint)
        address sender;         // who shared it
        address receiver;       // who may view it
        uint256 viewLimit;      // max number of views ever allowed
        uint256 viewsRemaining; // views left before permanent lock
        bool revoked;           // manually revoked by sender
        uint256 timestamp;      // block time of creation
    }

    uint256 private nextDocId = 1;
    mapping(uint256 => Document) private documents;
    mapping(address => uint256[]) private receiverInbox; // docIds per receiver

    event DocumentShared(
        uint256 indexed docId,
        address indexed sender,
        address indexed receiver,
        string cid,
        uint256 viewLimit
    );
    event DocumentAccessed(uint256 indexed docId, address indexed receiver, uint256 viewsRemaining);
    event DocumentRevoked(uint256 indexed docId, address indexed sender);
    event RelayerUpdated(address indexed oldRelayer, address indexed newRelayer);

    modifier onlyRelayer() {
        require(msg.sender == relayer, "SafeDox: caller is not the authorized relayer");
        _;
    }

    modifier onlyOwner() {
        require(msg.sender == owner, "SafeDox: caller is not the owner");
        _;
    }

    modifier docExists(uint256 docId) {
        require(documents[docId].timestamp != 0, "SafeDox: document does not exist");
        _;
    }

    constructor(address _relayer) {
        owner = msg.sender;
        relayer = _relayer == address(0) ? msg.sender : _relayer;
    }

    /// @notice Owner can rotate the relayer wallet (e.g. if the backend's key is compromised)
    function setRelayer(address newRelayer) external onlyOwner {
        require(newRelayer != address(0), "SafeDox: zero address");
        emit RelayerUpdated(relayer, newRelayer);
        relayer = newRelayer;
    }

    /// @notice Records a newly shared document. Called by the backend after
    ///         the ciphertext has been pinned to IPFS.
    /// @param sender Ethereum address of the document owner
    /// @param receiver Ethereum address of the sole authorized recipient
    /// @param cid IPFS Content Identifier of the encrypted file
    /// @param viewLimit Maximum number of times the document may ever be opened
    function shareDocument(
        address sender,
        address receiver,
        string calldata cid,
        uint256 viewLimit
    ) external onlyRelayer returns (uint256 docId) {
        require(sender != address(0) && receiver != address(0), "SafeDox: zero address");
        require(sender != receiver, "SafeDox: cannot share with yourself");
        require(bytes(cid).length > 0, "SafeDox: empty CID");
        require(viewLimit > 0, "SafeDox: viewLimit must be > 0");

        docId = nextDocId++;
        documents[docId] = Document({
            cid: cid,
            sender: sender,
            receiver: receiver,
            viewLimit: viewLimit,
            viewsRemaining: viewLimit,
            revoked: false,
            timestamp: block.timestamp
        });
        receiverInbox[receiver].push(docId);

        emit DocumentShared(docId, sender, receiver, cid, viewLimit);
    }

    /// @notice Authorizes one view of a document and decrements the counter.
    ///         Reverts if the document is revoked, exhausted, or the caller
    ///         is relaying on behalf of someone other than the receiver.
    /// @param docId The document to access
    /// @param requester The receiver's address (verified off-chain by the relayer)
    /// @return cid The IPFS CID to fetch, only returned if access is granted
    function accessDocument(uint256 docId, address requester)
        external
        onlyRelayer
        docExists(docId)
        returns (string memory cid)
    {
        Document storage doc = documents[docId];
        require(!doc.revoked, "SafeDox: document has been revoked");
        require(doc.receiver == requester, "SafeDox: requester is not the authorized receiver");
        require(doc.viewsRemaining > 0, "SafeDox: view limit exhausted");

        doc.viewsRemaining -= 1;
        emit DocumentAccessed(docId, requester, doc.viewsRemaining);
        return doc.cid;
    }

    /// @notice Sender can permanently revoke access before the view limit is reached.
    function revokeDocument(uint256 docId, address requester) external onlyRelayer docExists(docId) {
        Document storage doc = documents[docId];
        require(doc.sender == requester, "SafeDox: only the sender can revoke");
        require(!doc.revoked, "SafeDox: already revoked");
        doc.revoked = true;
        emit DocumentRevoked(docId, requester);
    }

    /// @notice Returns every document ID addressed to `receiver`. Free to call.
    function getInbox(address receiver) external view returns (uint256[] memory) {
        return receiverInbox[receiver];
    }

    /// @notice Returns full metadata for a document (does NOT decrement views). Free to call.
    function getDocumentInfo(uint256 docId)
        external
        view
        docExists(docId)
        returns (
            string memory cid,
            address sender,
            address receiver,
            uint256 viewLimit,
            uint256 viewsRemaining,
            bool revoked,
            uint256 timestamp
        )
    {
        Document storage doc = documents[docId];
        return (
            doc.cid,
            doc.sender,
            doc.receiver,
            doc.viewLimit,
            doc.viewsRemaining,
            doc.revoked,
            doc.timestamp
        );
    }

    /// @notice Convenience check used by the app before attempting to fetch from IPFS.
    function canAccess(uint256 docId, address requester) external view docExists(docId) returns (bool) {
        Document storage doc = documents[docId];
        return !doc.revoked && doc.receiver == requester && doc.viewsRemaining > 0;
    }
}
