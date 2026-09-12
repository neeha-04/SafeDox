class DocumentEntry {
  final int documentId;
  final String cid;
  final String senderAddress;
  final String receiverAddress;
  final int viewsPermitted;
  final int viewsRemaining;
  final bool isRevoked;
  final int timestamp;

  DocumentEntry({
    required this.documentId,
    required this.cid,
    required this.senderAddress,
    required this.receiverAddress,
    required this.viewsPermitted,
    required this.viewsRemaining,
    required this.isRevoked,
    required this.timestamp,
  });

  factory DocumentEntry.fromJson(Map<String, dynamic> json) {
    return DocumentEntry(
      documentId: json['documentId'],
      cid: json['cid'],
      senderAddress: json['senderAddress'],
      receiverAddress: json['receiverAddress'],
      viewsPermitted: json['viewsPermitted'],
      viewsRemaining: json['viewsRemaining'],
      isRevoked: json['isRevoked'],
      timestamp: json['timestamp'],
    );
  }

  bool get isAccessible => !isRevoked && viewsRemaining > 0;
}
