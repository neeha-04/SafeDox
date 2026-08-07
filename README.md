# SafeDox

A Secure Mobile Application for Document Sharing Using Blockchain, IPFS and End-to-End Encryption.
VTU Project Phase I (BIC685) — K S Institute of Technology.

## Structure

```
SafeDox/
├── contracts/
│   ├── SafeDoxContract.sol          # Solidity smart contract (deploy via Remix)
│   └── SafeDoxContract_ABI.json     # ABI used by the Flask backend
├── backend/                         # Flask coordinator (Layer 2)
│   ├── app.py
│   ├── encryption.py                # Module 2 — hybrid AES-256 + ECC
│   ├── ipfs_service.py              # Module 3 — Pinata/IPFS
│   ├── blockchain_service.py        # Module 4 — Web3.py
│   ├── test_crypto_compat.py        # run this first
│   ├── requirements.txt
│   └── .env.example
└── mobile/                          # Flutter app (Layer 1)
    ├── pubspec.yaml
    └── lib/
        ├── main.dart
        ├── models/document_entry.dart
        ├── services/
        │   ├── session.dart
        │   ├── key_management_service.dart   # Module 1
        │   ├── api_service.dart
        │   └── crypto_service.dart           # Module 6
        └── screens/
            ├── login_screen.dart
            ├── upload_screen.dart
            ├── received_documents_screen.dart
            └── document_viewer_screen.dart
```

See the full setup guide provided in chat for step-by-step instructions
covering VS Code, Remix deployment, Pinata, running the backend, running
the Flutter app, and pushing to GitHub.
