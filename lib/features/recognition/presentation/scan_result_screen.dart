import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../app/router/app_router.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/media/artwork.dart';
import '../../../core/widgets/collectible_image.dart';
import '../../../core/widgets/pressable.dart';
import '../../../core/widgets/ui.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../catalog/application/catalog_providers.dart';
import '../../catalog/domain/catalog_models.dart';
import '../../catalog/presentation/publish_collectible_screen.dart';
import '../application/scan_controller.dart';
import '../domain/recognition_models.dart';

class ScanResultScreen extends ConsumerStatefulWidget {
  const ScanResultScreen({super.key});

  @override
  ConsumerState<ScanResultScreen> createState() => _ScanResultScreenState();
}

enum _FeedbackState { idle, sending, sent }

class _ScanResultScreenState extends ConsumerState<ScanResultScreen> {
  int? _chosen;
  _FeedbackState _feedback = _FeedbackState.idle;

  Future<void> _sendFeedback(RecognitionResult result, RecognitionFeedback feedback) async {
    setState(() => _feedback = _FeedbackState.sending);
    try {
      await ref.read(recognitionRepositoryProvider).sendFeedback(result.analysisId, feedback);
      if (mounted) setState(() => _feedback = _FeedbackState.sent);
    } catch (_) {
      if (!mounted) return;
      setState(() => _feedback = _FeedbackState.idle);
      showToast(context, context.l10n.feedbackFailed, error: true);
    }
  }

  void _confirm(RecognitionResult result) {
    final chosen = _chosen;
    _sendFeedback(
      result,
      chosen != null
          ? RecognitionFeedback(verdict: FeedbackVerdict.choseMatch, collectibleId: chosen)
          : RecognitionFeedback(verdict: FeedbackVerdict.correct, collectibleId: result.catalogMatch?.collectibleId),
    );
  }

  Future<void> _correct(RecognitionResult result) async {
    final correction = await showModalBottomSheet<RecognitionFeedback>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _CorrectionSheet(),
    );
    if (correction != null && mounted) await _sendFeedback(result, correction);
  }

  /// Continuing with a proposed match is an answer too; it is sent quietly and
  /// flagged as implicit, unless the user already answered explicitly.
  void _recordChoice(RecognitionResult result, CatalogMatch match) {
    if (result.analysisId.isEmpty || _feedback != _FeedbackState.idle) return;
    unawaited(
      ref
          .read(recognitionRepositoryProvider)
          .sendFeedback(
            result.analysisId,
            RecognitionFeedback(
              verdict: FeedbackVerdict.choseMatch,
              collectibleId: match.collectibleId,
              implicit: true,
            ),
          )
          .catchError((Object _) {}),
    );
  }

  void _newScan() {
    ref.read(scanControllerProvider.notifier).reset();
    context.pop();
  }

  void _retake() {
    // Back to the preview with the same photo, ready to crop or replace.
    ref.read(scanControllerProvider.notifier).cancel();
    context.pop();
  }

  void _openMatch(CatalogMatch match) {
    if (match.auctionOpen && match.auctionId != null) {
      context.push(Routes.overTabs(Routes.auction(match.auctionId!)));
    } else {
      context.push(Routes.overTabs(Routes.collectible(match.collectibleId)));
    }
  }

  void _register(RecognitionResult result) {
    final scan = ref.read(scanControllerProvider);
    context.push(
      Routes.publishCollectible,
      extra: PublishPrefill(
        name: result.productName,
        category: result.catalogCategory ?? result.category,
        description: prefillDescription(result, context.l10n),
        photoPath: scan.imagePath,
        photoQuarterTurns: scan.quarterTurns,
        analysisId: result.analysisId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final brand = context.brand;
    final result = ref.watch(scanControllerProvider.select((state) => state.result));
    if (result == null) {
      return Scaffold(
        appBar: AppBar(),
        body: EmptyState(message: l10n.notDetected, actionLabel: l10n.newScan, onAction: _newScan),
      );
    }
    final matches = result.allMatches;
    final requiresChoice = result.suggestedAction == SuggestedAction.reviewMatches && matches.isNotEmpty;
    final selected = _chosen == null
        ? null
        : matches.firstWhere((m) => m.collectibleId == _chosen, orElse: () => matches.first);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.resultTitle)),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          Space.gutter,
          Space.xs,
          Space.gutter,
          Space.xxl + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          ContentWidth(
            child: _Reveal(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    result.detected ? (result.productName ?? l10n.notDetected) : l10n.notDetected,
                    style: context.text.headlineSmall,
                  ),
                  const SizedBox(height: Space.sm),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: StatusBadge(status: result.purchaseStatus),
                  ),
                  if (result.reason != null) ...[
                    const SizedBox(height: Space.sm),
                    Text(result.reason!, style: context.text.bodyMedium),
                  ],
                  if (result.confidence != null) ...[
                    const SizedBox(height: Space.lg),
                    _ConfidenceBar(value: result.confidence!),
                  ],
                  const SizedBox(height: Space.lg),
                  _Facts(result: result),
                  if (matches.isNotEmpty) ...[
                    const SizedBox(height: Space.xl),
                    Text(requiresChoice ? l10n.alternatives : l10n.catalogMatch, style: context.text.titleMedium),
                    if (requiresChoice) ...[
                      const SizedBox(height: Space.xxs),
                      Text(l10n.chooseMatchHint, style: context.text.bodySmall?.copyWith(color: brand.muted)),
                    ],
                    const SizedBox(height: Space.sm),
                    for (final match in matches) ...[
                      _MatchCard(
                        match: match,
                        selected: requiresChoice
                            ? _chosen == match.collectibleId
                            : identical(match, result.catalogMatch),
                        onTap: requiresChoice
                            ? () => setState(() => _chosen = match.collectibleId)
                            : () => _openMatch(match),
                      ),
                      const SizedBox(height: Space.sm),
                    ],
                  ],
                  const SizedBox(height: Space.lg),
                  ..._actions(context, result, requiresChoice, selected),
                  if (result.analysisId.isNotEmpty) ...[
                    const SizedBox(height: Space.lg),
                    _FeedbackCard(state: _feedback, onYes: () => _confirm(result), onNo: () => _correct(result)),
                  ],
                  const SizedBox(height: Space.lg),
                  Text(l10n.resultDisclaimer, style: context.text.bodySmall?.copyWith(color: brand.muted)),
                  if (result.modelVersion != null) ...[
                    const SizedBox(height: Space.xxs),
                    Text(
                      l10n.modelUsed(result.modelVersion!),
                      style: context.text.bodySmall?.copyWith(color: brand.muted),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _actions(BuildContext context, RecognitionResult result, bool requiresChoice, CatalogMatch? selected) {
    final l10n = context.l10n;
    final primary = switch (result.suggestedAction) {
      SuggestedAction.placeBid when result.catalogMatch != null => BusyButton(
        label: l10n.actionPlaceBid,
        icon: Icons.gavel,
        onPressed: () => _openMatch(result.catalogMatch!),
      ),
      SuggestedAction.viewRecord when result.catalogMatch != null => BusyButton(
        label: l10n.actionViewRecord,
        icon: Icons.inventory_2_outlined,
        onPressed: () => _openMatch(result.catalogMatch!),
      ),
      SuggestedAction.reviewMatches when requiresChoice => BusyButton(
        label: selected?.auctionOpen == true ? l10n.actionPlaceBid : l10n.actionViewRecord,
        icon: Icons.arrow_forward,
        onPressed: selected == null
            ? null
            : () {
                _recordChoice(result, selected);
                _openMatch(selected);
              },
      ),
      SuggestedAction.registerItem => BusyButton(
        label: l10n.actionRegister,
        icon: Icons.add,
        onPressed: () => _register(result),
      ),
      _ => BusyButton(label: l10n.actionRetake, icon: Icons.photo_camera_outlined, onPressed: _retake),
    };
    // A detected piece the catalogue doesn't know can always be registered,
    // whatever action the server suggested first.
    final canAlsoRegister =
        result.detected &&
        result.purchaseStatus == PurchaseStatus.notInCatalog &&
        result.suggestedAction != SuggestedAction.registerItem;
    return [
      primary,
      const SizedBox(height: Space.xs),
      if (canAlsoRegister)
        OutlinedButton.icon(
          onPressed: () => _register(result),
          icon: const Icon(Icons.add),
          label: Text(l10n.actionRegister),
        ),
      if (result.suggestedAction != SuggestedAction.retakePhoto)
        OutlinedButton.icon(onPressed: _retake, icon: const Icon(Icons.crop_rotate), label: Text(l10n.actionRetake)),
      TextButton.icon(onPressed: _newScan, icon: const Icon(Icons.refresh), label: Text(l10n.newScan)),
    ];
  }
}

class StatusBadge extends StatelessWidget {
  const StatusBadge({super.key, required this.status});
  final PurchaseStatus status;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final brand = context.brand;
    final (label, icon, color) = switch (status) {
      PurchaseStatus.available => (l10n.statusAvailable, Icons.gavel, brand.success),
      PurchaseStatus.unavailable => (l10n.statusUnavailable, Icons.inventory_2_outlined, brand.info),
      PurchaseStatus.notInCatalog => (l10n.statusNotInCatalog, Icons.search_off, brand.muted),
      PurchaseStatus.requiresVerification => (l10n.statusRequiresVerification, Icons.help_outline, brand.warning),
      PurchaseStatus.unsupportedProduct => (l10n.statusUnsupported, Icons.block, brand.danger),
    };
    return InfoChip(label: label, icon: icon, color: color);
  }
}

class _ConfidenceBar extends StatelessWidget {
  const _ConfidenceBar({required this.value});
  final double value;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final brand = context.brand;
    final percent = (value * 100).round();
    final color = value >= 0.75
        ? brand.success
        : value >= 0.4
        ? brand.warning
        : brand.danger;
    return Semantics(
      label: '${l10n.confidenceLabel}: ${l10n.confidenceValue(percent)}',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(l10n.confidenceLabel, style: context.text.labelLarge)),
                Text(l10n.confidenceValue(percent), style: context.text.labelLarge?.copyWith(color: color)),
              ],
            ),
            const SizedBox(height: Space.xs),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: value),
              duration: Motion.of(context, const Duration(milliseconds: 600)),
              curve: Motion.enter,
              builder: (_, animated, _) => ClipRRect(
                borderRadius: BorderRadius.circular(Radii.pill),
                child: LinearProgressIndicator(
                  value: animated,
                  minHeight: 8,
                  color: color,
                  backgroundColor: brand.line,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Facts extends StatelessWidget {
  const _Facts({required this.result});
  final RecognitionResult result;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final brand = context.brand;
    Widget row(String label, String? value) => value == null
        ? const SizedBox.shrink()
        : Container(
            padding: const EdgeInsets.symmetric(vertical: Space.sm),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: brand.line)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 2,
                  child: Text(label, style: context.text.bodyMedium?.copyWith(color: brand.muted)),
                ),
                const SizedBox(width: Space.sm),
                Expanded(
                  flex: 3,
                  child: Text(value, style: context.text.bodyMedium, textAlign: TextAlign.end),
                ),
              ],
            ),
          );

    Widget chips(String title, List<String> values, {Color? color}) => values.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: Space.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.labelLarge),
                const SizedBox(height: Space.xs),
                Wrap(
                  spacing: Space.xs,
                  runSpacing: Space.xs,
                  children: [for (final value in values) InfoChip(label: value, color: color)],
                ),
              ],
            ),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row(l10n.category, result.catalogCategory ?? result.category),
        for (final (label, value) in scanDetails(result, l10n)) row(label, value),
        chips(l10n.visibleText, result.visibleText),
        chips(l10n.ambiguities, result.ambiguities, color: brand.warning),
      ],
    );
  }
}

class _MatchCard extends StatelessWidget {
  const _MatchCard({required this.match, required this.selected, required this.onTap});
  final CatalogMatch match;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final brand = context.brand;
    return Pressable(
      onTap: onTap,
      semanticLabel: '${match.name}, ${l10n.matchScore((match.score * 100).round())}',
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.fast),
        decoration: BoxDecoration(
          color: brand.surfaceRaised,
          borderRadius: BorderRadius.circular(Radii.md),
          border: Border.all(color: selected ? brand.accent : brand.line, width: selected ? 2 : 1),
        ),
        padding: const EdgeInsets.all(Space.sm),
        child: ExcludeSemantics(
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(Radii.sm),
                child: SizedBox(
                  width: 64,
                  height: 64,
                  child: CollectibleImage(
                    artworkFor(name: match.name, category: match.category, url: match.imageUrl),
                    cacheWidth: 64,
                  ),
                ),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(match.name, style: context.text.titleSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: Space.xxs),
                    Wrap(
                      spacing: Space.xs,
                      runSpacing: Space.xxs,
                      children: [
                        InfoChip(label: l10n.matchScore((match.score * 100).round())),
                        if (match.auctionOpen)
                          InfoChip(label: l10n.openAuctionTag, icon: Icons.gavel, color: brand.success),
                      ],
                    ),
                  ],
                ),
              ),
              Icon(
                selected ? Icons.radio_button_checked : Icons.chevron_right,
                color: selected ? brand.accent : brand.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fade + slight upward slide on first build.
class _Reveal extends StatelessWidget {
  const _Reveal({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Motion.of(context, Motion.slow),
      curve: Motion.enter,
      child: child,
      builder: (_, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(offset: Offset(0, 12 * (1 - value)), child: child),
      ),
    );
  }
}

/// Everything the scan saw that the publish form has no field for, as a
/// starting description the user can edit.
String? prefillDescription(RecognitionResult result, AppLocalizations l10n) {
  final lines = [for (final (label, value) in scanDetails(result, l10n)) '$label: $value'];
  return lines.isEmpty ? null : lines.join('\n');
}

/// Brand, model and the other things the scan saw, each with its name. Attribute names come from
/// the vision model, in English: the usual ones are named in the app's language. A brand or model
/// the model repeats as an attribute is listed once.
List<(String, String)> scanDetails(RecognitionResult result, AppLocalizations l10n) {
  final details = [
    if (result.brand case final brand?) (l10n.brand, brand),
    if (result.model case final model?) (l10n.model, model),
  ];
  for (final MapEntry(:key, :value) in result.attributes.entries) {
    final name = key.trim().toLowerCase().replaceAll(RegExp(r'[\s\-]+'), '_');
    if (name == 'brand' && result.brand != null || name == 'model' && result.model != null) continue;
    final label = switch (name) {
      'brand' => l10n.brand,
      'model' => l10n.model,
      'color' || 'colour' => l10n.scanAttrColor,
      'material' => l10n.scanAttrMaterial,
      'packaging' || 'packaging_present' || 'packaging_type' => l10n.scanAttrPackaging,
      'condition' || 'condition_signs' => l10n.scanAttrCondition,
      'platform' => l10n.scanAttrPlatform,
      'set_number' => l10n.scanAttrSetNumber,
      'edition' => l10n.scanAttrEdition,
      'region' => l10n.scanAttrRegion,
      'grading' => l10n.scanAttrGrading,
      'text_language' => l10n.scanAttrTextLanguage,
      'character' => l10n.scanAttrCharacter,
      'franchise' => l10n.scanAttrFranchise,
      'series' => l10n.scanAttrSeries,
      _ => _humanize(key),
    };
    details.add((label, value));
  }
  return details;
}

/// "display_base" → "Display base", for a name the app does not know.
String _humanize(String key) {
  final words = key.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
  return words.isEmpty ? key : words[0].toUpperCase() + words.substring(1);
}

class _FeedbackCard extends StatelessWidget {
  const _FeedbackCard({required this.state, required this.onYes, required this.onNo});
  final _FeedbackState state;
  final VoidCallback onYes;
  final VoidCallback onNo;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final brand = context.brand;
    final busy = state == _FeedbackState.sending;
    return Container(
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(
        color: brand.surfaceRaised,
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: brand.line),
      ),
      child: AnimatedSwitcher(
        duration: Motion.of(context, Motion.fast),
        child: state == _FeedbackState.sent
            ? Row(
                key: const ValueKey('sent'),
                children: [
                  Icon(Icons.check_circle_outline, color: brand.success),
                  const SizedBox(width: Space.sm),
                  Expanded(child: Text(l10n.feedbackThanks, style: context.text.bodyMedium)),
                ],
              )
            : Column(
                key: const ValueKey('ask'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(l10n.feedbackQuestion, style: context.text.titleMedium),
                  const SizedBox(height: Space.xxs),
                  Text(l10n.feedbackBody, style: context.text.bodySmall?.copyWith(color: brand.muted)),
                  const SizedBox(height: Space.sm),
                  Wrap(
                    spacing: Space.xs,
                    runSpacing: Space.xs,
                    children: [
                      OutlinedButton.icon(
                        onPressed: busy ? null : onYes,
                        icon: const Icon(Icons.thumb_up_outlined),
                        label: Text(l10n.feedbackYes),
                      ),
                      OutlinedButton.icon(
                        onPressed: busy ? null : onNo,
                        icon: const Icon(Icons.edit_outlined),
                        label: Text(l10n.feedbackNo),
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}

class _CorrectionSheet extends ConsumerStatefulWidget {
  const _CorrectionSheet();

  @override
  ConsumerState<_CorrectionSheet> createState() => _CorrectionSheetState();
}

/// What it really is: a name (free text) and a category from the fixed
/// taxonomy, so the answer becomes a usable training label. Falls back to a
/// text field when the server does not offer the taxonomy.
class _CorrectionSheetState extends ConsumerState<_CorrectionSheet> {
  final _name = TextEditingController();
  final _category = TextEditingController();
  TaxonomyCategory? _picked;

  @override
  void dispose() {
    _name.dispose();
    _category.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(
    RecognitionFeedback(
      verdict: FeedbackVerdict.incorrect,
      correctedName: _name.text,
      correctedCategory: _picked?.name ?? _category.text,
      correctedCategorySlug: _picked?.slug,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final brand = context.brand;
    final taxonomy = ref.watch(taxonomyProvider).value ?? const <TaxonomyCategory>[];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.gutter, Space.lg, Space.gutter, Space.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.correctionTitle, style: context.text.titleLarge),
            const SizedBox(height: Space.xs),
            Text(l10n.correctionBody, style: context.text.bodyMedium?.copyWith(color: brand.muted)),
            const SizedBox(height: Space.md),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(labelText: l10n.correctionName),
            ),
            const SizedBox(height: Space.sm),
            if (taxonomy.isEmpty)
              TextField(
                controller: _category,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(labelText: l10n.correctionCategory),
              )
            else
              DropdownButtonFormField<TaxonomyCategory>(
                initialValue: _picked,
                isExpanded: true,
                decoration: InputDecoration(labelText: l10n.correctionCategory),
                items: [
                  for (final category in taxonomy)
                    DropdownMenuItem(
                      value: category,
                      child: Text(category.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (category) => setState(() => _picked = category),
              ),
            const SizedBox(height: Space.lg),
            BusyButton(label: l10n.correctionSend, icon: Icons.send_outlined, onPressed: _submit),
          ],
        ),
      ),
    );
  }
}
