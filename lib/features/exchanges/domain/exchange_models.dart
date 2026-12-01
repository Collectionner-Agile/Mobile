import '../../../core/utils/json.dart';

/// Where an exchange proposal stands (HU07). Only [pending] can still be answered, and only it
/// keeps the offered piece committed.
enum ExchangeStatus {
  pending,
  accepted,
  rejected,
  cancelled;

  /// A status this version does not know offers no action: the server keeps the last word.
  static ExchangeStatus parse(String? value) => switch (value) {
    'pending' => pending,
    'accepted' => accepted,
    'rejected' => rejected,
    _ => cancelled,
  };

  bool get isPending => this == pending;
}

/// What the person looking at an exchange is to it.
enum ExchangeRole { proposer, recipient, outsider }

/// One side of an exchange. [id] is null if the server no longer has the piece.
typedef ExchangePiece = ({int? id, String name, String? imageUrl});

class Exchange {
  const Exchange({
    required this.id,
    required this.status,
    required this.proposerId,
    required this.proposerName,
    required this.recipientId,
    required this.recipientName,
    required this.offered,
    required this.requested,
    this.message,
    this.createdAt,
    this.resolvedAt,
  });

  final int id;
  final ExchangeStatus status;
  final int proposerId;
  final String proposerName;
  final int recipientId;
  final String recipientName;

  /// The proposer's piece, committed while the proposal is pending.
  final ExchangePiece offered;

  /// The recipient's piece. Asking for it does not commit it.
  final ExchangePiece requested;
  final String? message;
  final DateTime? createdAt;
  final DateTime? resolvedAt;

  ExchangeRole roleOf(int? userId) {
    if (userId == null) return ExchangeRole.outsider;
    if (userId == proposerId) return ExchangeRole.proposer;
    if (userId == recipientId) return ExchangeRole.recipient;
    return ExchangeRole.outsider;
  }

  factory Exchange.fromJson(JsonMap json) => Exchange(
    id: json.requireInt('id'),
    status: ExchangeStatus.parse(json.stringOrNull('status')),
    proposerId: json.requireInt('proposerId'),
    proposerName: json.stringOrNull('proposerName') ?? '',
    recipientId: json.requireInt('recipientId'),
    recipientName: json.stringOrNull('recipientName') ?? '',
    offered: (
      id: json.intOrNull('offeredCollectibleId'),
      name: json.stringOrNull('offeredName') ?? '',
      imageUrl: json.stringOrNull('offeredImageUrl'),
    ),
    requested: (
      id: json.intOrNull('requestedCollectibleId'),
      name: json.stringOrNull('requestedName') ?? '',
      imageUrl: json.stringOrNull('requestedImageUrl'),
    ),
    message: json.stringOrNull('message'),
    createdAt: json.dateOrNull('createdAt'),
    resolvedAt: json.dateOrNull('resolvedAt'),
  );
}
