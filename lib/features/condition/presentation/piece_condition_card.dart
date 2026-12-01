import 'package:flutter/material.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/widgets/kit.dart' show AppCard;
import '../../../core/widgets/ui.dart';
import '../domain/condition_models.dart';
import 'condition_labels.dart';
import 'price_estimate_block.dart';

/// HU11, on a piece's page: the AI condition score it was published with, or that it has none.
class PieceConditionCard extends StatelessWidget {
  const PieceConditionCard({super.key, required this.condition});
  final AiCondition? condition;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final brand = context.brand;
    final muted = context.text.bodySmall?.copyWith(color: brand.muted);
    final condition = this.condition;
    if (condition == null) {
      return Row(
        key: const Key('piece-condition'),
        children: [
          Icon(Icons.auto_awesome_outlined, size: 18, color: brand.muted),
          const SizedBox(width: Space.xs),
          Expanded(
            child: Text(l10n.conditionNotAssessed, style: context.text.bodyMedium?.copyWith(color: brand.muted)),
          ),
        ],
      );
    }
    return AppCard(
      key: const Key('piece-condition'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: InfoChip(label: l10n.conditionAssessed, icon: Icons.auto_awesome_outlined, color: brand.info),
          ),
          const SizedBox(height: Space.xs),
          Text(conditionScoreLine(l10n, condition.score), style: context.text.titleLarge),
          const SizedBox(height: Space.xs),
          if (condition.price case final price?) ...[
            PriceEstimateBlock(price: price),
            const SizedBox(height: Space.xs),
          ],
          Text(l10n.conditionScale, style: muted),
          const SizedBox(height: Space.xxs),
          Text(l10n.conditionDisclaimer, style: muted),
        ],
      ),
    );
  }
}
