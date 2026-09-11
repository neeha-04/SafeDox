// document_model.dart
//
// UI-facing representation of a shared document. Wraps the raw on-chain
// SafeDoxDocument (see api_service.dart) with a couple of derived
// convenience getters used by the inbox/list screens.

import '../services/api_service.dart';

enum DocumentStatus { active, exhausted, revoked }

class DocumentEntry {
  final SafeDoxDocument chainData;
  final String? filenameHint; // best-effort, not authoritative

  DocumentEntry({required this.chainData, this.filenameHint});

  int get docId => chainData.docId;
  String get cid => chainData.cid;
  String get sender => chainData.sender;
  String get receiver => chainData.receiver;
  int get viewLimit => chainData.viewLimit;
  int get viewsRemaining => chainData.viewsRemaining;

  DocumentStatus get status {
    if (chainData.revoked) return DocumentStatus.revoked;
    if (chainData.viewsRemaining <= 0) return DocumentStatus.exhausted;
    return DocumentStatus.active;
  }

  String get statusLabel {
    switch (status) {
      case DocumentStatus.active:
        return '$viewsRemaining / $viewLimit views left';
      case DocumentStatus.exhausted:
        return 'View limit reached — gone forever';
      case DocumentStatus.revoked:
        return 'Revoked by sender';
    }
  }

  DateTime get sharedAt =>
      DateTime.fromMillisecondsSinceEpoch(chainData.timestamp * 1000, isUtc: true);
}
