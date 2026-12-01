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

/// The answer to an assessment of five photos. Publishing sends only [id]: the server copies the
/// score from its own record.
class ConditionAssessment {
  const ConditionAssessment({required this.id, required this.score, this.observations});

  final String id;
  final ConditionScore score;
  final String? observations;

  factory ConditionAssessment.fromJson(JsonMap json) {
    final score = ConditionScore.tryParse(json['score']);
    if (score == null) throw const FormatException('Score outside the closed scale');
    return ConditionAssessment(
      id: json.requireString('assessment_id'),
      score: score,
      observations: json.stringOrNull('observations'),
    );
  }
}

/// The score a published piece carries.
class AiCondition {
  const AiCondition({required this.score, this.assessedAt});

  final ConditionScore score;
  final DateTime? assessedAt;

  static AiCondition? tryParse(JsonMap? json) {
    final score = json == null ? null : ConditionScore.tryParse(json['score']);
    return score == null ? null : AiCondition(score: score, assessedAt: json!.dateOrNull('assessedAt'));
  }
}
