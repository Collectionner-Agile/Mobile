import 'package:flutter/material.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/widgets/ui.dart';
import '../domain/condition_models.dart';

/// The AI's suggested price range, always next to what it is not.
class PriceEstimateBlock extends StatelessWidget {
  const PriceEstimateBlock({super.key, required this.price});
  final PriceEstimate price;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final range = price.min == price.max
        ? context.money(price.min)
        : '${context.money(price.min)} – ${context.money(price.max)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.conditionPriceTitle, style: context.text.labelLarge),
        Text(range, style: context.text.titleLarge),
        const SizedBox(height: Space.xxs),
        Text(l10n.conditionPriceNote, style: context.text.bodySmall?.copyWith(color: context.brand.muted)),
      ],
    );
  }
}
