import '../../../core/media/artwork.dart';
import '../../../core/utils/json.dart';

class Bid {
  const Bid({required this.id, required this.amount, this.bidderId, this.bidderName, this.createdAt});

  final int id;
  final double amount;
  final int? bidderId;
  final String? bidderName;
  final DateTime? createdAt;

  factory Bid.fromJson(JsonMap json) => Bid(
    id: json.requireInt('id'),
    amount: json.doubleOrNull('amount') ?? 0,
    bidderId: json.intOrNull('bidderId'),
    bidderName: json.stringOrNull('bidderName'),
    createdAt: json.dateOrNull('createdAt'),
  );
}

class Auction {
  const Auction({
    required this.id,
    required this.communityId,
    required this.auctioneerId,
    required this.collectibleId,
    required this.startingPrice,
    required this.isOpen,
    this.auctioneerName,
    this.collectibleName,
    this.collectibleImage,
    this.currentHighestBid,
    this.bidCount = 0,
    this.deadline,
    this.createdAt,
    this.bids = const [],
    this.closedAt,
    this.winnerId,
    this.winnerName,
    this.winningBid,
  });

  final int id;
  final int communityId;
  final int auctioneerId;
  final String? auctioneerName;
  final int collectibleId;
  final String? collectibleName;
  final String? collectibleImage;
  final double startingPrice;
  final double? currentHighestBid;
  final int bidCount;
  final DateTime? deadline;
  final DateTime? createdAt;
  final bool isOpen;
  final List<Bid> bids;

  /// Set once the server has closed the auction and fixed its result.
  final DateTime? closedAt;

  /// Official winner from the server (null while open, or when nobody bid).
  final int? winnerId;
  final String? winnerName;
  final double? winningBid;

  bool get settled => closedAt != null;

  /// Who is ahead, or who won once settled.
  int? get leaderId => settled ? winnerId : (bids.isEmpty ? null : bids.first.bidderId);

  /// Image for the lot: the piece's photo, else its curated artwork.
  String get artwork => artworkFor(name: collectibleName ?? '', url: collectibleImage);

  /// Highest amount on record, or the starting price before any bid.
  double get currentPrice => currentHighestBid ?? startingPrice;

  bool isLive(DateTime now) => isOpen && deadline != null && deadline!.isAfter(now);

  /// Share of the bidding window still left, from 1 (just opened) to 0. Null
  /// when the backend did not send the opening time.
  double? remainingFraction(DateTime now) {
    if (deadline == null || createdAt == null) return null;
    final total = deadline!.difference(createdAt!).inSeconds;
    if (total <= 0) return null;
    return (deadline!.difference(now).inSeconds / total).clamp(0.0, 1.0);
  }

  /// The round amount bids move in at this price.
  double get bidStep => currentPrice < 100
      ? 1
      : currentPrice < 1000
      ? 10
      : 50;

  /// The server takes the starting price as the first bid; after that a bid must be strictly above
  /// [currentPrice], and the UI proposes the smallest round step above it.
  double minimumNextBid() => bidCount == 0 ? startingPrice : ((currentPrice / bidStep).floor() + 1) * bidStep;

  /// Whether the server would take [amount] as the next bid.
  bool acceptsAmount(double amount) => bidCount == 0 ? amount >= startingPrice : amount > currentPrice;

  factory Auction.fromJson(JsonMap json) => Auction(
    id: json.requireInt('id'),
    communityId: json.intOrNull('communityId') ?? 0,
    auctioneerId: json.intOrNull('auctioneerId') ?? 0,
    auctioneerName: json.stringOrNull('auctioneerName'),
    collectibleId: json.intOrNull('collectibleId') ?? 0,
    collectibleName: json.stringOrNull('collectibleName'),
    collectibleImage: json.stringOrNull('collectibleImage'),
    startingPrice: json.doubleOrNull('startingPrice') ?? 0,
    currentHighestBid: json.doubleOrNull('currentHighestBid'),
    bidCount: json.intOrNull('bidCount') ?? 0,
    deadline: json.dateOrNull('deadline'),
    createdAt: json.dateOrNull('createdAt'),
    isOpen: json.boolOr('isOpen', fallback: json.boolOr('open')),
    bids: json.objects('bids').map(Bid.fromJson).toList(growable: false)..sort((a, b) => b.amount.compareTo(a.amount)),
    closedAt: json.dateOrNull('closedAt'),
    winnerId: json.intOrNull('winnerId'),
    winnerName: json.stringOrNull('winnerName'),
    winningBid: json.doubleOrNull('winningBid'),
  );
}
