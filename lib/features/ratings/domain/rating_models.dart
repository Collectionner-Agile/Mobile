import '../../../core/utils/json.dart';

/// The operations that let their two sides rate each other (HU09), once finished: a completed
/// sale and an accepted exchange. The names are the ones the server uses.
enum RatingOperation {
  sale,
  exchange;

  static RatingOperation parse(String? value) => value == 'exchange' ? exchange : sale;
}

class Rating {
  const Rating({
    required this.id,
    required this.operation,
    required this.score,
    required this.raterName,
    this.comment,
    this.raterId,
    this.ratedId,
    this.createdAt,
    this.editableUntil,
  });

  final int id;
  final RatingOperation operation;

  /// 1 to 5.
  final int score;
  final String? comment;
  final int? raterId;
  final String raterName;
  final int? ratedId;
  final DateTime? createdAt;

  /// Until when its author may change it.
  final DateTime? editableUntil;

  bool canEdit(DateTime now) => editableUntil?.isAfter(now) ?? false;

  factory Rating.fromJson(JsonMap json) => Rating(
    id: json.requireInt('id'),
    operation: RatingOperation.parse(json.stringOrNull('operationType')),
    score: json.requireInt('score').clamp(1, 5),
    comment: json.stringOrNull('comment'),
    raterId: json.intOrNull('raterId'),
    raterName: json.stringOrNull('raterName') ?? '',
    ratedId: json.intOrNull('ratedId'),
    createdAt: json.dateOrNull('createdAt'),
    editableUntil: json.dateOrNull('editableUntil'),
  );
}

/// What the signed-in participant of an operation can do about rating the other side.
class RatingEligibility {
  const RatingEligibility({
    required this.eligible,
    required this.counterpartName,
    this.reason,
    this.counterpartId,
    this.rating,
  });

  /// Whether a new rating may be created now.
  final bool eligible;

  /// Why not, as an error code of the contract.
  final String? reason;
  final int? counterpartId;
  final String counterpartName;

  /// The rating already given for this operation, if any.
  final Rating? rating;

  factory RatingEligibility.fromJson(JsonMap json) {
    final rating = json.objectOrNull('rating');
    return RatingEligibility(
      eligible: json.boolOr('eligible'),
      reason: json.stringOrNull('reason'),
      counterpartId: json.intOrNull('counterpartId'),
      counterpartName: json.stringOrNull('counterpartName') ?? '',
      rating: rating == null ? null : Rating.fromJson(rating),
    );
  }
}

/// What others have said about a collector.
class Reputation {
  const Reputation({required this.count, required this.ratings, this.average});

  /// Null when nobody has rated them: there is no score to show.
  final double? average;
  final int count;

  /// The most recent ones, newest first.
  final List<Rating> ratings;

  factory Reputation.fromJson(JsonMap json) => Reputation(
    average: json.doubleOrNull('average'),
    count: json.requireInt('count'),
    ratings: json.objects('ratings').map(Rating.fromJson).toList(growable: false),
  );
}
