import '../../../core/utils/json.dart';

/// The closed scale of the AI condition score (HU11). No other value exists.
enum ConditionScore {
  excellent(10),
  veryGood(8),
  good(6),
  fair(4),
  poor(2);

  const ConditionScore(this.value);
  final int value;

  /// The score exactly as sent, or null: anything else is a failed assessment, never rounded.
  static ConditionScore? tryParse(Object? raw) {
    if (raw is! num) return null;
    for (final score in values) {
      if (score.value == raw) return score;
    }
    return null;
  }
}

/// A rough price range in soles that the model suggests from the photos. It is not an appraisal,
/// and the app never copies it into a value or a sale price.
class PriceEstimate {
  const PriceEstimate({required this.min, required this.max});

  final int min;
  final int max;

  /// A usable range or null: a doubtful one is not shown, and never repaired.
  static PriceEstimate? tryParse(JsonMap? json) {
    final min = json?['min'];
    final max = json?['max'];
    if (min is! int || max is! int || min < 1 || max < min) return null;
    return PriceEstimate(min: min, max: max);
  }
}

/// The answer to an assessment of five photos. Publishing sends only [id]: the server copies the
/// score and the price estimate from its own record.
class ConditionAssessment {
  const ConditionAssessment({required this.id, required this.score, this.observations, this.price});

  final String id;
  final ConditionScore score;
  final String? observations;
  final PriceEstimate? price;

  factory ConditionAssessment.fromJson(JsonMap json) {
    final score = ConditionScore.tryParse(json['score']);
    if (score == null) throw const FormatException('Score outside the closed scale');
    return ConditionAssessment(
      id: json.requireString('assessment_id'),
      score: score,
      observations: json.stringOrNull('observations'),
      price: PriceEstimate.tryParse(json.objectOrNull('price_estimate')),
    );
  }
}

/// The score a published piece carries.
class AiCondition {
  const AiCondition({required this.score, this.assessedAt, this.price});

  final ConditionScore score;
  final DateTime? assessedAt;
  final PriceEstimate? price;

  static AiCondition? tryParse(JsonMap? json) {
    final score = json == null ? null : ConditionScore.tryParse(json['score']);
    if (score == null) return null;
    return AiCondition(
      score: score,
      assessedAt: json!.dateOrNull('assessedAt'),
      price: PriceEstimate.tryParse(json.objectOrNull('priceEstimate')),
    );
  }
}
