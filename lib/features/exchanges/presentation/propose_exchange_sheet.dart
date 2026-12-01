import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../app/router/app_router.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/collectible_image.dart';
import '../../../core/widgets/kit.dart' show AppCard;
import '../../../core/widgets/ui.dart';
import '../../auth/application/session_controller.dart';
import '../../catalog/application/catalog_providers.dart';
import '../../catalog/domain/catalog_models.dart';
import '../domain/exchange_models.dart';

/// HU07: the signed-in user offers one of their free pieces for [requested]. Returns the new
/// proposal, or null if dismissed.
Future<Exchange?> showProposeExchangeSheet(BuildContext context, {required Collectible requested}) =>
    showModalBottomSheet<Exchange>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ProposeExchangeSheet(requested: requested),
    );

class _ProposeExchangeSheet extends ConsumerStatefulWidget {
  const _ProposeExchangeSheet({required this.requested});
  final Collectible requested;

  @override
  ConsumerState<_ProposeExchangeSheet> createState() => _ProposeExchangeSheetState();
}

class _ProposeExchangeSheetState extends ConsumerState<_ProposeExchangeSheet> {
  final _message = TextEditingController();
  int? _offered;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Which pieces are free may have changed since the catalogue was loaded.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.invalidate(collectiblesProvider);
    });
  }

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _submit(int offered) async {
    FocusScope.of(context).unfocus();
    final message = _message.text.trim();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final exchange = await ref
          .read(exchangeRepositoryProvider)
          .propose(
            offeredCollectibleId: offered,
            requestedCollectibleId: widget.requested.id,
            message: message.isEmpty ? null : message,
          );
      if (mounted) Navigator.of(context).pop(exchange);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = describeError(error, context.l10n));
      final code = error is ApiException ? error.errorCode : null;
      // One of the two pieces changed: reload both sides so the choices match the server.
      if (code == 'EXCHANGE_PIECE_COMMITTED' || code == 'EXCHANGE_NOT_OWNER') {
        ref
          ..invalidate(collectiblesProvider)
          ..invalidate(collectibleProvider(widget.requested.id));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Leaves the sheet for the publish form.
  void _publish() {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.push(Routes.publishCollectible);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final brand = context.brand;
    final userId = ref.watch(currentUserProvider)?.id;
    final free = ref
        .watch(collectiblesProvider)
        .whenData(
          (all) => [
            for (final piece in all)
              if (piece.ownerId == userId && !piece.isInProcess && piece.id != widget.requested.id) piece,
          ],
        );
    final selected = (free.value ?? const <Collectible>[]).any((piece) => piece.id == _offered) ? _offered : null;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.proposeExchange, style: context.text.titleLarge),
            const SizedBox(height: Space.xxs),
            Text(
              l10n.proposeWanted(widget.requested.name, widget.requested.ownerName ?? ''),
              style: context.text.bodyMedium?.copyWith(color: brand.muted),
            ),
            const SizedBox(height: Space.md),
            AsyncSwitch(
              value: free,
              onRetry: () => ref.invalidate(collectiblesProvider),
              data: (pieces) => pieces.isEmpty
                  ? EmptyState(
                      icon: Icons.inventory_2_outlined,
                      message: l10n.proposeEmpty,
                      body: l10n.proposeEmptyBody,
                      actionLabel: l10n.publishItem,
                      onAction: _publish,
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(l10n.proposeChoose, style: context.text.titleSmall),
                        const SizedBox(height: Space.xs),
                        for (final piece in pieces)
                          Padding(
                            padding: const EdgeInsets.only(bottom: Space.xs),
                            child: _Offer(
                              key: Key('offer-${piece.id}'),
                              piece: piece,
                              selected: piece.id == selected,
                              onTap: _busy ? null : () => setState(() => _offered = piece.id),
                            ),
                          ),
                        const SizedBox(height: Space.xs),
                        TextField(
                          key: const Key('exchange-message'),
                          controller: _message,
                          enabled: !_busy,
                          textCapitalization: TextCapitalization.sentences,
                          minLines: 2,
                          maxLines: 4,
                          maxLength: 500,
                          decoration: InputDecoration(labelText: l10n.proposeMessage, alignLabelWithHint: true),
                        ),
                        Text(l10n.proposeCommits, style: context.text.bodySmall?.copyWith(color: brand.muted)),
                      ],
                    ),
            ),
            if (_error != null) ...[
              const SizedBox(height: Space.sm),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  key: const Key('exchange-error'),
                  style: context.text.bodySmall?.copyWith(color: brand.danger),
                ),
              ),
            ],
            if (free.value?.isNotEmpty ?? false) ...[
              const SizedBox(height: Space.lg),
              BusyButton(
                key: const Key('exchange-submit'),
                label: l10n.proposeSubmit,
                icon: Icons.swap_horiz_rounded,
                busy: _busy,
                onPressed: selected == null ? null : () => _submit(selected),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One of my pieces, to be chosen as the offer.
class _Offer extends StatelessWidget {
  const _Offer({super.key, required this.piece, required this.selected, required this.onTap});
  final Collectible piece;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final brand = context.brand;
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: AppCard(
        onTap: onTap,
        padding: const EdgeInsets.all(Space.sm),
        child: Row(
          children: [
            Icon(
              selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
              color: selected ? brand.accent : brand.muted,
            ),
            const SizedBox(width: Space.sm),
            ClipRRect(
              borderRadius: BorderRadius.circular(Radii.sm),
              child: SizedBox.square(
                dimension: 44,
                child: ColoredBox(color: brand.surfaceMuted, child: CollectibleImage(piece.artwork, cacheWidth: 96)),
              ),
            ),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Text(piece.name, style: context.text.titleSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
  }
}
