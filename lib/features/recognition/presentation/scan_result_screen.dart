import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/media/local_file.dart';
import '../../../app/providers.dart';
import '../../../app/router/app_router.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/media/artwork.dart';
import '../../../core/media/image_pipeline.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/collectible_image.dart';
import '../../../core/widgets/pressable.dart';
import '../../../core/widgets/ui.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../auctions/application/bid_events.dart' show timeAgo;
import '../../catalog/application/catalog_providers.dart';
import '../../catalog/domain/catalog_models.dart';
import '../../catalog/presentation/publish_collectible_screen.dart';
import '../../favorites/favorites.dart';
import '../application/scan_controller.dart';
import '../application/scan_history.dart';
import '../domain/recognition_models.dart';

class ScanResultScreen extends ConsumerStatefulWidget {
  const ScanResultScreen({super.key, this.recordId});

  /// A past scan from the history; null shows the scan just made.
  final String? recordId;

  @override
  ConsumerState<ScanResultScreen> createState() => _ScanResultScreenState();
}

enum _FeedbackState { idle, sending, sent }

class _ScanResultScreenState extends ConsumerState<ScanResultScreen> {
  int? _chosen;
  _FeedbackState _feedback = _FeedbackState.idle;

  /// What the user said the piece really is, once that answer was sent.
  RecognitionFeedback? _correction;

  Future<void> _sendFeedback(RecognitionResult result, RecognitionFeedback feedback) async {
    setState(() => _feedback = _FeedbackState.sending);
    try {
      await ref.read(recognitionRepositoryProvider).sendFeedback(result.analysisId, feedback);
      if (!mounted) return;
      setState(() {
        _feedback = _FeedbackState.sent;
        _correction = feedback.verdict == FeedbackVerdict.incorrect ? feedback : null;
      });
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
  void _recordChoice(RecognitionResult result, CatalogMatch match) => _sendQuietly(
    result,
    RecognitionFeedback(verdict: FeedbackVerdict.choseMatch, collectibleId: match.collectibleId, implicit: true),
  );

  void _sendQuietly(RecognitionResult result, RecognitionFeedback feedback) {
    if (result.analysisId.isEmpty || _feedback != _FeedbackState.idle) return;
    unawaited(
      ref.read(recognitionRepositoryProvider).sendFeedback(result.analysisId, feedback).catchError((Object _) {}),
    );
  }

  bool get _isPast => widget.recordId != null;

  /// Back to the scanner: closing this result, or leaving the history it was opened from.
  void _backToScanner() => _isPast ? context.go(Routes.scan) : context.pop();

  void _newScan() {
    ref.read(scanControllerProvider.notifier).reset();
    _backToScanner();
  }

  void _useNewPhoto(String path) {
    ref.read(scanControllerProvider.notifier).usePhoto(path);
    _backToScanner();
  }

  /// Straight to the camera. Closing it without a photo keeps this result on screen.
  Future<void> _takeAnother() async {
    final path = await context.push<String>(Routes.camera);
    if (path != null && mounted) _useNewPhoto(path);
  }

  Future<void> _pickAnother() async {
    final l10n = context.l10n;
    try {
      final picked = await ImageSourcePicker().pick(ImageSource.gallery);
      if (picked != null && mounted) _useNewPhoto(picked.path);
    } on PickException {
      if (mounted) showToast(context, l10n.permissionGalleryDenied, error: true);
    } catch (_) {
      if (mounted) showToast(context, l10n.imageUnreadable, error: true);
    }
  }

  void _openMatch(CatalogMatch match) {
    if (match.auctionOpen && match.auctionId != null) {
      context.push(Routes.overTabs(Routes.auction(match.auctionId!)));
    } else {
      context.push(Routes.overTabs(Routes.collectible(match.collectibleId)));
    }
  }

  /// The photo of the scan being shown, when it can still be attached to a new piece.
  (String?, int) _photo() {
    if (!_isPast) {
      final scan = ref.read(scanControllerProvider);
      return (scan.imagePath, scan.quarterTurns);
    }
    final record = _record(ref.read(scanHistoryProvider));
    final path = record?.photoPath;
    return path != null && localFileExists(path) ? (path, record!.quarterTurns) : (null, 0);
  }

  ScanRecord? _record(List<ScanRecord> history) => history.where((r) => r.id == widget.recordId).firstOrNull;

  /// Opens the publish form with what is known. With a [correction], the user's words replace the
  /// AI's, and its description of the piece is left out: it described something else.
  void _register(RecognitionResult result, {RecognitionFeedback? correction}) {
    String? typed(String? value) => value == null || value.trim().isEmpty ? null : value.trim();
    final correctedName = typed(correction?.correctedName);
    final (photoPath, quarterTurns) = _photo();
    context.push(
      Routes.publishCollectible,
      extra: PublishPrefill(
        name: correctedName ?? result.productName,
        category: typed(correction?.correctedCategory) ?? result.catalogCategory ?? result.category,
        description: correctedName == null ? prefillDescription(result, context.l10n) : null,
        photoPath: photoPath,
        photoQuarterTurns: quarterTurns,
        analysisId: result.analysisId,
      ),
    );
  }

  /// "None of these is it": that answers the proposal, and leads to registering the piece.
  void _noneOfThem(RecognitionResult result) {
    _sendQuietly(result, const RecognitionFeedback(verdict: FeedbackVerdict.incorrect, implicit: true));
    _register(result);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final brand = context.brand;
    final live = ref.watch(scanControllerProvider.select((state) => state.result));
    final history = ref.watch(scanHistoryProvider);
    final past = _isPast ? _record(history) : null;
    final result = _isPast ? past?.restored : live;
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
    final registered = history.where((r) => r.id == result.analysisId).firstOrNull?.publishedCollectibleId;
    final ownPiece = !requiresChoice && (result.catalogMatch?.ownedByMe ?? false);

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
                  Wrap(
                    spacing: Space.xs,
                    runSpacing: Space.xs,
                    children: [
                      StatusBadge(status: result.purchaseStatus, reasonCode: result.reasonCode),
                      if (ownPiece) InfoChip(label: l10n.yourItem, icon: Icons.person_outline, color: brand.info),
                    ],
                  ),
                  if (result.reason != null) ...[
                    const SizedBox(height: Space.sm),
                    Text(result.reason!, style: context.text.bodyMedium),
                  ],
                  if (past != null) ...[
                    const SizedBox(height: Space.sm),
                    Text(
                      l10n.pastResultNote(timeAgo(context, past.at)),
                      style: context.text.bodySmall?.copyWith(color: brand.muted),
                    ),
                  ],
                  // What can be done comes first; what the photo showed is detail below it.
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
                        showOwner: requiresChoice,
                        reloadPhoto: _isPast,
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
                  if (registered != null) ...[
                    const SizedBox(height: Space.sm),
                    Text(l10n.alreadyRegistered, style: context.text.bodyMedium),
                  ] else if (result.reasonCode == 'NOT_OFFERED' && !ownPiece) ...[
                    const SizedBox(height: Space.sm),
                    Text(l10n.notOfferedNext, style: context.text.bodyMedium),
                  ],
                  const SizedBox(height: Space.lg),
                  // Spaced here once: the actions differ from one answer to another.
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: Space.xs,
                    children: _actions(context, result, requiresChoice, selected, registered),
                  ),
                  if (result.confidence != null) ...[
                    const SizedBox(height: Space.lg),
                    _ConfidenceBar(value: result.confidence!),
                  ],
                  const SizedBox(height: Space.lg),
                  _Facts(result: result),
                  if (result.analysisId.isNotEmpty) ...[
                    const SizedBox(height: Space.lg),
                    _FeedbackCard(
                      state: _feedback,
                      onYes: () => _confirm(result),
                      onNo: () => _correct(result),
                      onRegister: _correction == null || registered != null
                          ? null
                          : () => _register(result, correction: _correction),
                    ),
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

  /// Every answer of the scanner has a next step here: no result is a dead end.
  List<Widget> _actions(
    BuildContext context,
    RecognitionResult result,
    bool requiresChoice,
    CatalogMatch? selected,
    int? registered,
  ) {
    final l10n = context.l10n;
    final newScan = TextButton.icon(onPressed: _newScan, icon: const Icon(Icons.refresh), label: Text(l10n.newScan));
    Widget secondary(String label, IconData icon, VoidCallback onPressed) =>
        OutlinedButton.icon(onPressed: onPressed, icon: Icon(icon), label: Text(label));
    final takeAnother = secondary(l10n.actionRetake, Icons.photo_camera_outlined, _takeAnother);

    if (registered != null) {
      return [
        BusyButton(
          label: l10n.actionViewMyPiece,
          icon: Icons.inventory_2_outlined,
          onPressed: () => context.push(Routes.overTabs(Routes.collectible(registered))),
        ),
        takeAnother,
        newScan,
      ];
    }

    final match = result.catalogMatch;
    // What opening a piece leads to, in the words of what can be done there.
    String openLabel(CatalogMatch? piece) {
      if (piece == null) return l10n.actionViewRecord;
      if (piece.ownedByMe) return piece.auctionOpen ? l10n.actionViewMyAuction : l10n.actionViewMyPiece;
      if (piece.auctionOpen) return l10n.actionPlaceBid;
      return piece.onSale ? l10n.actionBuy : l10n.actionViewRecord;
    }

    final primary = switch (result.suggestedAction) {
      SuggestedAction.placeBid || SuggestedAction.viewRecord when match != null => BusyButton(
        label: openLabel(match),
        icon: match.auctionOpen ? Icons.gavel : Icons.inventory_2_outlined,
        onPressed: () => _openMatch(match),
      ),
      SuggestedAction.reviewMatches when requiresChoice => BusyButton(
        label: openLabel(selected),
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
      _ => BusyButton(label: l10n.actionRetake, icon: Icons.photo_camera_outlined, onPressed: _takeAnother),
    };

    final retaking = switch (result.suggestedAction) {
      SuggestedAction.placeBid || SuggestedAction.viewRecord => match == null,
      SuggestedAction.reviewMatches => !requiresChoice,
      SuggestedAction.registerItem => false,
      SuggestedAction.retakePhoto => true,
    };
    final matched =
        result.suggestedAction == SuggestedAction.placeBid || result.suggestedAction == SuggestedAction.viewRecord;
    final others = matched && match != null && !match.ownedByMe;
    return [
      primary,
      if (requiresChoice) secondary(l10n.actionNoneMatches, Icons.add, () => _noneOfThem(result)),
      if (retaking) ...[
        secondary(l10n.scanGallery, Icons.photo_library_outlined, _pickAnother),
        secondary(
          switch (result.purchaseStatus) {
            PurchaseStatus.unsupportedProduct => l10n.actionRegisterAnyway,
            // A piece it did detect but the catalogue lacks is simply registered.
            PurchaseStatus.notInCatalog when result.detected => l10n.actionRegister,
            _ => l10n.actionRegisterByHand,
          },
          Icons.edit_note_outlined,
          () => _register(result),
        ),
      ],
      if (others) ...[
        if (result.reasonCode == 'NOT_OFFERED' || result.reasonCode == 'SALE_RESERVED')
          _FavoriteAction(match.collectibleId),
        secondary(l10n.actionRegisterMine, Icons.add, () => _register(result)),
      ],
      // "Confirmed" is still the server's best guess: it may be another piece, even one of yours.
      if (matched && match != null) secondary(l10n.actionNotThisOne, Icons.search_off, () => _noneOfThem(result)),
      // A detected piece the catalogue doesn't know can always be registered,
      // whatever action the server suggested first.
      if (!retaking &&
          result.detected &&
          result.purchaseStatus == PurchaseStatus.notInCatalog &&
          result.suggestedAction != SuggestedAction.registerItem)
        secondary(l10n.actionRegister, Icons.add, () => _register(result)),
      if (!retaking) takeAnother,
      newScan,
    ];
  }
}

/// Saving a piece nobody offers yet, to look at it again later.
class _FavoriteAction extends ConsumerWidget {
  const _FavoriteAction(this.collectibleId);
  final int collectibleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final saved = ref.watch(favoritesProvider).contains(collectibleId);
    return OutlinedButton.icon(
      onPressed: () => ref.read(favoritesProvider.notifier).toggle(collectibleId),
      icon: Icon(saved ? Icons.favorite : Icons.favorite_border),
      label: Text(saved ? l10n.actionRemoveFavorite : l10n.actionSaveFavorite),
    );
  }
}

/// The badge's words. "Available" and "not offered" each cover several ways of being offered,
/// which the reason code tells apart.
String scanStatusLabel(AppLocalizations l10n, PurchaseStatus status, String? reasonCode) => switch (status) {
  PurchaseStatus.available => switch (reasonCode) {
    'ON_SALE' || 'OWN_ON_SALE' => l10n.statusOnSale,
    'OPEN_AUCTION' || 'OWN_OPEN_AUCTION' => l10n.statusAvailable,
    _ => l10n.statusOffered,
  },
  PurchaseStatus.unavailable => switch (reasonCode) {
    'SALE_RESERVED' => l10n.statusReserved,
    'OWN_NOT_OFFERED' => l10n.statusOwnNotOffered,
    _ => l10n.statusUnavailable,
  },
  PurchaseStatus.notInCatalog => l10n.statusNotInCatalog,
  PurchaseStatus.requiresVerification => l10n.statusRequiresVerification,
  PurchaseStatus.unsupportedProduct => l10n.statusUnsupported,
};

class StatusBadge extends StatelessWidget {
  const StatusBadge({super.key, required this.status, this.reasonCode});
  final PurchaseStatus status;
  final String? reasonCode;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final brand = context.brand;
    final forSale = reasonCode == 'ON_SALE' || reasonCode == 'OWN_ON_SALE';
    final (icon, color) = switch (status) {
      PurchaseStatus.available => (forSale ? Icons.sell_outlined : Icons.gavel, brand.success),
      PurchaseStatus.unavailable => (Icons.inventory_2_outlined, brand.info),
      PurchaseStatus.notInCatalog => (Icons.search_off, brand.muted),
      PurchaseStatus.requiresVerification => (Icons.help_outline, brand.warning),
      PurchaseStatus.unsupportedProduct => (Icons.block, brand.danger),
    };
    return InfoChip(label: scanStatusLabel(l10n, status, reasonCode), icon: icon, color: color);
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

class _MatchCard extends ConsumerWidget {
  const _MatchCard({
    required this.match,
    required this.selected,
    required this.onTap,
    this.showOwner = false,
    this.reloadPhoto = false,
  });
  final CatalogMatch match;

  /// A result from the history is stored without the photos that came inside it, which are too big
  /// to keep: each piece is asked for its current one.
  final bool reloadPhoto;

  /// While choosing among pieces, each one says whether it is yours.
  final bool showOwner;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final brand = context.brand;
    // Until it arrives, and for a piece that is gone, an illustration stands in.
    final photo =
        match.imageUrl ?? (reloadPhoto ? ref.watch(collectibleProvider(match.collectibleId)).value?.coverUrl : null);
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
                    artworkFor(name: match.name, category: match.category, url: photo),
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
                        if (match.onSale)
                          InfoChip(
                            label: match.salePrice == null
                                ? l10n.statusOnSale
                                : l10n.salePriceTag(
                                    formatMoney(match.salePrice!, Localizations.localeOf(context).languageCode),
                                  ),
                            icon: Icons.sell_outlined,
                            color: brand.success,
                          ),
                        if (match.saleStatus == 'reserved')
                          InfoChip(label: l10n.statusReserved, icon: Icons.lock_clock_outlined, color: brand.warning),
                        if (showOwner && match.ownedByMe)
                          InfoChip(label: l10n.yourItem, icon: Icons.person_outline, color: brand.info),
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
  const _FeedbackCard({required this.state, required this.onYes, required this.onNo, this.onRegister});
  final _FeedbackState state;

  /// Set after a correction: the next step is registering what the piece really is.
  final VoidCallback? onRegister;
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
            ? Column(
                key: const ValueKey('sent'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.check_circle_outline, color: brand.success),
                      const SizedBox(width: Space.sm),
                      Expanded(child: Text(l10n.feedbackThanks, style: context.text.bodyMedium)),
                    ],
                  ),
                  if (onRegister != null) ...[
                    const SizedBox(height: Space.sm),
                    OutlinedButton.icon(
                      onPressed: onRegister,
                      icon: const Icon(Icons.add),
                      label: Text(l10n.actionRegisterCorrected),
                    ),
                  ],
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
