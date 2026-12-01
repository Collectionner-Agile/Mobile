import '../../../l10n/generated/app_localizations.dart';
import '../domain/condition_models.dart';

/// The closed scale in the person's language: "8 de 10 · Muy bueno".
String conditionScoreLine(AppLocalizations l10n, ConditionScore score) =>
    l10n.conditionScoreLine(score.value, switch (score) {
      ConditionScore.excellent => l10n.conditionExcellent,
      ConditionScore.veryGood => l10n.conditionVeryGood,
      ConditionScore.good => l10n.conditionGood,
      ConditionScore.fair => l10n.conditionFair,
      ConditionScore.poor => l10n.conditionPoor,
    });
