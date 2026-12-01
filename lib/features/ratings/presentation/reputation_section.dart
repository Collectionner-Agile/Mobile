import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/kit.dart' show AppCard;
import '../../../core/widgets/ui.dart';
import '../application/rating_providers.dart';
import '../domain/rating_models.dart';

/// HU09, on a collector's public page: what the people who dealt with them say. With no ratings
/// there is no score, and it says so. Kept short: the collector's auctions and pieces come after.
class ReputationSection extends ConsumerWidget {
  const ReputationSection({super.key, required this.userId});
  final int userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final value = ref.watch(reputationProvider(userId));
    final Widget body;
    if (value.value case final reputation?) {
      body = reputation.count == 0 ? const _Unrated() : _Ratings(reputation: reputation);
    } else if (value.error case final error?) {
      body = _Failed(error: error, onRetry: () => ref.invalidate(reputationProvider(userId)));
    } else {
      body = const SizedBox(height: 72, child: Center(child: CircularProgressIndicator()));
    }
    return Column(
      key: const Key('reputation-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title: l10n.reputationTitle),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: body,
        ),
      ],
    );
  }
}

class _Unrated extends StatelessWidget {
  const _Unrated();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final muted = context.brand.muted;
    return AppCard(
      padding: const EdgeInsets.all(Space.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.star_outline_rounded, color: muted),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.reputationEmpty, style: context.text.titleSmall),
                const SizedBox(height: Space.xxs),
                Text(l10n.reputationEmptyBody, style: context.text.bodySmall?.copyWith(color: muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Failed extends StatelessWidget {
  const _Failed({required this.error, required this.onRetry});
  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => AppCard(
    padding: const EdgeInsets.fromLTRB(Space.md, Space.sm, Space.md, Space.xxs),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(describeError(error, context.l10n), style: context.text.bodyMedium),
        TextButton(onPressed: onRetry, child: Text(context.l10n.retry)),
      ],
    ),
  );
}

/// The average and count, then the newest ratings: a few at first, the rest on request.
class _Ratings extends StatefulWidget {
  const _Ratings({required this.reputation});
  final Reputation reputation;

  @override
  State<_Ratings> createState() => _RatingsState();
}

class _RatingsState extends State<_Ratings> {
  static const _atFirst = 3;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final ratings = widget.reputation.ratings;
    final shown = _all ? ratings : ratings.take(_atFirst);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Summary(reputation: widget.reputation),
        if (ratings.isNotEmpty) ...[
          const SizedBox(height: Space.md),
          Text(context.l10n.reputationRecent, style: context.text.titleSmall),
        ],
        for (final rating in shown) ...[const SizedBox(height: Space.sm), _RatingCard(rating: rating)],
        if (!_all && ratings.length > _atFirst)
          TextButton(
            onPressed: () => setState(() => _all = true),
            child: Text(context.l10n.reputationShowAll(ratings.length)),
          ),
      ],
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.reputation});
  final Reputation reputation;

  @override
  Widget build(BuildContext context) {
    final average = reputation.average;
    return AppCard(
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: Space.sm,
        runSpacing: Space.xxs,
        children: [
          if (average != null) ...[
            // Written like every other rating in the app.
            Text(average.toStringAsFixed(1), style: Fonts.figures(context.text.headlineMedium)),
            RatingStars(rating: average, size: 20),
          ],
          Text(
            context.l10n.reputationCount(reputation.count),
            style: context.text.bodyMedium?.copyWith(color: context.brand.muted),
          ),
        ],
      ),
    );
  }
}

class _RatingCard extends StatelessWidget {
  const _RatingCard({required this.rating});
  final Rating rating;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final muted = context.text.bodySmall?.copyWith(color: context.brand.muted);
    return AppCard(
      padding: const EdgeInsets.all(Space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('@${rating.raterName}', style: context.text.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: Space.xxs),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: Space.xs,
            runSpacing: Space.xxs,
            children: [
              RatingStars(rating: rating.score.toDouble()),
              Text(
                [
                  rating.operation == RatingOperation.exchange ? l10n.reputationFromExchange : l10n.reputationFromSale,
                  if (rating.createdAt case final date?) formatDate(date, context.languageCode),
                ].join(' · '),
                style: muted,
              ),
            ],
          ),
          if (rating.comment case final comment?) ...[
            const SizedBox(height: Space.xxs),
            Text(comment, style: context.text.bodyMedium),
          ],
        ],
      ),
    );
  }
}
