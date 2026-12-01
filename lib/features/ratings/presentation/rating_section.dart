import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/kit.dart' show AppCard;
import '../../../core/widgets/ui.dart';
import '../application/rating_providers.dart';
import '../domain/rating_models.dart';
import 'rating_sheet.dart';

/// HU09, on a finished operation: rating the other side, or the rating already given and whether
/// it can still be edited. Show it only for a completed sale or an accepted exchange, to the two
/// people in it; the server decides the rest.
class RatingSection extends ConsumerWidget {
  const RatingSection({super.key, required this.operation, required this.operationId});
  final RatingOperation operation;
  final int operationId;

  Future<void> _open(BuildContext context, WidgetRef ref, RatingEligibility eligibility, Rating? existing) async {
    final key = (operation: operation, id: operationId);
    final saved = await showRatingSheet(
      context,
      operation: key,
      counterpartName: eligibility.counterpartName,
      existing: existing,
    );
    if (saved == null || !context.mounted) return;
    ref.invalidate(ratingEligibilityProvider(key));
    if (eligibility.counterpartId case final rated?) ref.invalidate(reputationProvider(rated));
    showToast(context, existing == null ? context.l10n.ratingSent : context.l10n.ratingUpdated);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final muted = context.text.bodySmall?.copyWith(color: context.brand.muted);
    final key = (operation: operation, id: operationId);
    return AppCard(
      key: const Key('rating-section'),
      child: AsyncSwitch(
        value: ref.watch(ratingEligibilityProvider(key)),
        onRetry: () => ref.invalidate(ratingEligibilityProvider(key)),
        loading: const SizedBox(height: 80, child: Center(child: CircularProgressIndicator())),
        data: (eligibility) {
          final rating = eligibility.rating;
          if (rating != null) {
            final editable = rating.canEdit(DateTime.now());
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l10n.ratingYours(eligibility.counterpartName), style: context.text.titleSmall),
                const SizedBox(height: Space.xs),
                Align(
                  alignment: Alignment.centerLeft,
                  child: RatingStars(rating: rating.score.toDouble(), size: 22),
                ),
                if (rating.comment case final comment?) ...[
                  const SizedBox(height: Space.xs),
                  Text(comment, style: context.text.bodyMedium),
                ],
                const SizedBox(height: Space.sm),
                if (editable) ...[
                  Text(l10n.ratingEditableUntil(formatDate(rating.editableUntil!, context.languageCode)), style: muted),
                  const SizedBox(height: Space.xs),
                  OutlinedButton.icon(
                    key: const Key('rating-edit'),
                    onPressed: () => _open(context, ref, eligibility, rating),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: Text(l10n.ratingEdit),
                  ),
                ] else
                  Text(l10n.ratingEditClosed, style: muted),
              ],
            );
          }
          if (!eligibility.eligible) {
            return Text(
              describeErrorCode(eligibility.reason, l10n) ?? l10n.ratingUnavailable,
              style: context.text.bodyMedium,
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.ratingPrompt, style: context.text.bodyMedium),
              const SizedBox(height: Space.sm),
              BusyButton(
                key: const Key('rating-create'),
                label: l10n.rateUser(eligibility.counterpartName),
                icon: Icons.star_outline_rounded,
                onPressed: () => _open(context, ref, eligibility, null),
              ),
            ],
          );
        },
      ),
    );
  }
}
