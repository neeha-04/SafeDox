// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title SafeDoxContract
/// @notice On-chain access-control ledger for the SafeDox document sharing system.
/// @dev v2 — "relayer" pattern. The Flask backend holds ONE wallet that relays
///      every transaction (see blockchain_service.py's simplification note).
///      Because msg.sender is therefore always the backend's address, the
///      contract can't use msg.sender to identify the real sender/receiver.
///      Instead, only the trusted backend wallet (backendRelayer) may call
///      the state-changing functions, and it explicitly passes in which
///      real user it's acting on behalf of. This keeps the view-count /
///      revocation logic exactly as designed while making the backend
///      relay model actually work.
contract SafeDoxContract {

    struct DocumentRecord {
        string cid;
        address senderAddress;
        address receiverAddress;
        uint256 viewsPermitted;
        uint256 viewsRemaining;
        bool isRevoked;
        uint256 timestamp;
    }

    address public backendRelayer;

    mapping(uint256 => DocumentRecord) private documents;
    mapping(address => uint256[]) private receiverIndex;
    mapping(address => uint256[]) private senderIndex;
    uint256 private nextDocumentId;

    event DocumentShared(
        uint256 indexed documentId,
        address indexed sender,
        address indexed receiver,
        string cid,
        uint256 viewsPermitted,
        uint256 timestamp
    );
    event DocumentAccessed(uint256 indexed documentId, address indexed receiver, uint256 viewsRemaining);
    event AccessRevoked(uint256 indexed documentId, address indexed sender);

    modifier onlyRelayer() {
        require(msg.sender == backendRelayer, "SafeDox: caller is not the trusted relayer");
        _;
    }

    constructor() {
        backendRelayer = msg.sender;
    }

    function shareDocument(
        string calldata cid,
        address senderAddress,
        address receiverAddress,
        uint256 viewsPermitted
    ) external onlyRelayer returns (uint256 documentId) {
        require(bytes(cid).length > 0, "SafeDox: empty CID");
        require(senderAddress != address(0), "SafeDox: invalid sender");
        require(receiverAddress != address(0), "SafeDox: invalid receiver");
        require(viewsPermitted > 0, "SafeDox: view limit must be > 0");

        documentId = nextDocumentId++;

        documents[documentId] = DocumentRecord({
            cid: cid,
            senderAddress: senderAddress,
            receiverAddress: receiverAddress,
            viewsPermitted: viewsPermitted,
            viewsRemaining: viewsPermitted,
            isRevoked: false,
            timestamp: block.timestamp
        });

        receiverIndex[receiverAddress].push(documentId);
        senderIndex[senderAddress].push(documentId);

        emit DocumentShared(documentId, senderAddress, receiverAddress, cid, viewsPermitted, block.timestamp);
    }

    function accessDocument(uint256 documentId, address callerAddress)
        external
        onlyRelayer
        returns (string memory cid)
    {
        DocumentRecord storage record = documents[documentId];

        require(record.receiverAddress == callerAddress, "SafeDox: not the authorised receiver");
        require(record.viewsRemaining > 0, "SafeDox: view limit exhausted");
        require(!record.isRevoked, "SafeDox: access has been revoked");

        record.viewsRemaining -= 1;

        emit DocumentAccessed(documentId, callerAddress, record.viewsRemaining);

        return record.cid;
    }

    function revokeAccess(uint256 documentId, address callerAddress) external onlyRelayer {
        require(documents[documentId].senderAddress == callerAddress, "SafeDox: not the sender");
        documents[documentId].isRevoked = true;
        emit AccessRevoked(documentId, callerAddress);
    }

    function getDocumentsForReceiver(address receiverAddress) external view returns (uint256[] memory) {
        return receiverIndex[receiverAddress];
    }

    function getDocumentsForSender(address senderAddress) external view returns (uint256[] memory) {
        return senderIndex[senderAddress];
    }

    function getDocument(uint256 documentId) external view returns (
        string memory cid,
        address senderAddress,
        address receiverAddress,
        uint256 viewsPermitted,
        uint256 viewsRemaining,
        bool isRevoked,
        uint256 timestamp
    ) {
        DocumentRecord storage r = documents[documentId];
        return (r.cid, r.senderAddress, r.receiverAddress, r.viewsPermitted, r.viewsRemaining, r.isRevoked, r.timestamp);
    }
}
