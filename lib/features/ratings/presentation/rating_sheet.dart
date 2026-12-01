import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/ui.dart';
import '../application/rating_providers.dart';
import '../domain/rating_models.dart';

/// HU09: stars and an optional comment for [counterpartName], or a change to [existing]. Returns
/// the rating as the server saved it, or null if dismissed.
Future<Rating?> showRatingSheet(
  BuildContext context, {
  required RatedOperation operation,
  required String counterpartName,
  Rating? existing,
}) => showModalBottomSheet<Rating>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _RatingSheet(operation: operation, counterpartName: counterpartName, existing: existing),
);

/// Refusals that sending again cannot fix: the sheet then only offers to close.
const _finalRefusals = {
  'RATING_DUPLICATE',
  'RATING_EDIT_WINDOW_CLOSED',
  'RATING_NOT_ELIGIBLE',
  'RATING_NOT_PARTICIPANT',
};

class _RatingSheet extends ConsumerStatefulWidget {
  const _RatingSheet({required this.operation, required this.counterpartName, this.existing});
  final RatedOperation operation;
  final String counterpartName;
  final Rating? existing;

  @override
  ConsumerState<_RatingSheet> createState() => _RatingSheetState();
}

class _RatingSheetState extends ConsumerState<_RatingSheet> {
  late int? _score = widget.existing?.score;
  late final _comment = TextEditingController(text: widget.existing?.comment);
  bool _busy = false;
  bool _refused = false;
  String? _error;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _submit(int score) async {
    FocusScope.of(context).unfocus();
    final text = _comment.text.trim();
    final comment = text.isEmpty ? null : text;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repository = ref.read(ratingRepositoryProvider);
      final existing = widget.existing;
      final saved = existing == null
          ? await repository.create(
              operation: widget.operation.operation,
              operationId: widget.operation.id,
              score: score,
              comment: comment,
            )
          : await repository.update(existing.id, score: score, comment: comment);
      if (mounted) Navigator.of(context).pop(saved);
    } catch (error) {
      if (!mounted) return;
      final refused = error is ApiException && _finalRefusals.contains(error.errorCode);
      setState(() {
        _error = describeError(error, context.l10n);
        _refused = refused;
      });
      // The page underneath then shows what the server holds.
      if (refused) ref.invalidate(ratingEligibilityProvider(widget.operation));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final brand = context.brand;
    final score = _score;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.rateUser(widget.counterpartName), style: context.text.titleLarge),
            const SizedBox(height: Space.md),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                for (var stars = 1; stars <= 5; stars++)
                  IconButton(
                    key: Key('star-$stars'),
                    tooltip: l10n.ratingStarOption(stars),
                    isSelected: score == stars,
                    iconSize: 36,
                    onPressed: _busy || _refused ? null : () => setState(() => _score = stars),
                    icon: Icon(
                      score != null && stars <= score ? Icons.star_rounded : Icons.star_outline_rounded,
                      color: brand.accent,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: Space.md),
            TextField(
              key: const Key('rating-comment'),
              controller: _comment,
              enabled: !_busy && !_refused,
              textCapitalization: TextCapitalization.sentences,
              minLines: 2,
              maxLines: 5,
              maxLength: 500,
              decoration: InputDecoration(labelText: l10n.ratingComment, alignLabelWithHint: true),
            ),
            if (_error != null) ...[
              const SizedBox(height: Space.xs),
              Semantics(
                liveRegion: true,
                child: Text(_error!, style: context.text.bodyMedium?.copyWith(color: brand.danger)),
              ),
            ],
            const SizedBox(height: Space.md),
            if (_refused)
              OutlinedButton(
                key: const Key('rating-close'),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.close),
              )
            else
              BusyButton(
                key: const Key('rating-submit'),
                label: widget.existing == null ? l10n.ratingSubmit : l10n.saveChanges,
                icon: Icons.check_rounded,
                busy: _busy,
                onPressed: score == null ? null : () => _submit(score),
              ),
          ],
        ),
      ),
    );
  }
}
