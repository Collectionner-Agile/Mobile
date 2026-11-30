import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../app/router/app_router.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/media/artwork.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/collectible_image.dart';
import '../../../core/widgets/kit.dart' show UserAvatar;
import '../../../core/widgets/ui.dart';
import '../../auth/application/session_controller.dart';
import '../../catalog/application/catalog_providers.dart';
import '../../success/success_screen.dart';
import '../application/auction_live.dart';
import '../application/auction_providers.dart';
import '../application/watchlist.dart';
import '../domain/auction_models.dart';
import 'widgets/auction_card.dart';

class AuctionDetailScreen extends ConsumerWidget {
  const AuctionDetailScreen({super.key, required this.id});
  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auction = ref.watch(auctionProvider(id));
    final l10n = context.l10n;
    // Kept open while this screen is: bids from others and the result arrive by themselves.
    final live = ref.watch(auctionLiveProvider(id)).value;
    ref.listen(auctionLiveProvider(id).select((value) => value.value?.update), (previous, update) {
      if (update == null || identical(previous, update) || !context.mounted) return;
      final me = ref.read(currentUserProvider)?.username;
      switch (update.type) {
        case 'bid' when update.bidderName != me && update.amount != null:
          showToast(context, l10n.liveNewBid('@${update.bidderName ?? '—'}', context.money(update.amount!)),
              icon: Icons.bolt_rounded);
        case 'closed':
          showToast(context, l10n.liveAuctionClosed, icon: Icons.emoji_events_outlined);
        case 'cancelled':
          showToast(context, l10n.liveAuctionCancelled, icon: Icons.block_rounded);
      }
    });
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.lotNumber(id)),
        actions: [
          if (live?.state == LiveState.live) const _LiveBadge(),
          FollowAuctionButton(auctionId: id),
          const SizedBox(width: Space.xs),
        ],
      ),
      body: AsyncSwitch(
        value: auction,
        onRetry: () => ref.invalidate(auctionProvider(id)),
        data: (data) => RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(auctionProvider(id));
            await ref.read(auctionProvider(id).future).catchError((Object _) => data);
          },
          child: _AuctionBody(auction: data),
        ),
      ),
    );
  }
}

/// Small red dot + "Live" while the stream is connected.
class _LiveBadge extends StatelessWidget {
  const _LiveBadge();

  @override
  Widget build(BuildContext context) {
    final brand = context.brand;
    return Semantics(
      label: context.l10n.liveBadge,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.xs),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(color: brand.live, shape: BoxShape.circle),
              child: const SizedBox.square(dimension: 8),
            ),
            const SizedBox(width: 6),
            ExcludeSemantics(
              child: Text(context.l10n.liveBadge, style: context.text.labelMedium?.copyWith(color: brand.live)),
            ),
          ],
        ),
      ),
    );
  }
}

class _AuctionBody extends ConsumerWidget {
  const _AuctionBody({required this.auction});
  final Auction auction;

  Future<void> _bid(BuildContext context, WidgetRef ref) async {
    final placed = await showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      builder: (_) => _BidSheet(auction: auction),
    );
    if (placed != null && context.mounted) {
      ref
        ..invalidate(auctionProvider(auction.id))
        ..invalidate(auctionsProvider);
      unawaited(HapticFeedback.mediumImpact());
      final l10n = context.l10n;
      unawaited(
        context.push(
          Routes.success,
          extra: SuccessArgs(
            title: l10n.bidSuccessTitle,
            message: l10n.bidSuccessBody(context.money(placed), auction.collectibleName ?? l10n.lotNumber(auction.id)),
            icon: Icons.gavel,
            primaryLabel: l10n.backToAuction,
            primaryRoute: Routes.auction(auction.id),
            secondaryLabel: l10n.keepExploring,
            secondaryRoute: Routes.home,
          ),
        ),
      );
    }
  }

  Future<void> _cancel(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final ok = await confirmDialog(
      context,
      title: l10n.cancelAuction,
      body: l10n.cancelAuctionConfirm,
      confirmLabel: l10n.cancelAuction,
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    try {
      await ref.read(auctionRepositoryProvider).cancel(auction.id);
      ref
        ..invalidate(auctionsProvider)
        ..invalidate(collectiblesProvider)
        ..invalidate(collectibleProvider(auction.collectibleId));
      if (!context.mounted) return;
      showToast(context, l10n.auctionCancelled);
      context.pop();
    } catch (error) {
      if (context.mounted) showToast(context, describeError(error, l10n), error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final brand = context.brand;
    final user = ref.watch(currentUserProvider);
    final now = ref.watch(clockProvider).value ?? DateTime.now();
    final live = auction.isLive(now);
    final isOwner = user != null && user.id == auction.auctioneerId;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 720;
        final image = ClipRRect(
          borderRadius: BorderRadius.circular(Radii.md),
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: ColoredBox(
              color: brand.surface,
              child: CollectibleImage(
                artworkFor(name: auction.collectibleName ?? '', url: auction.collectibleImage),
                fit: BoxFit.cover,
                cacheWidth: 600,
              ),
            ),
          ),
        );
        final info = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(auction.collectibleName ?? '—', style: context.text.headlineSmall),
            const SizedBox(height: Space.xs),
            const SizedBox(height: Space.xs),
            if (live) ...[
              Text(l10n.closesIn, style: context.text.bodySmall?.copyWith(color: brand.muted)),
              const SizedBox(height: Space.xxs),
            ],
            CountdownBlocks(auction: auction),
            const SizedBox(height: Space.md),
            Row(
              children: [
                Expanded(
                  child: _Stat(label: l10n.currentBid, value: context.money(auction.currentPrice), emphasis: true),
                ),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: _Stat(label: l10n.startingPrice, value: context.money(auction.startingPrice)),
                ),
              ],
            ),
            const SizedBox(height: Space.sm),
            Text(
              [
                l10n.bidsCount(auction.bidCount),
                if (auction.deadline != null) l10n.closesAt(formatDateTime(auction.deadline!, context.languageCode)),
              ].join(' · '),
              style: context.text.bodySmall?.copyWith(color: brand.muted),
            ),
            if (auction.auctioneerName != null) ...[
              const SizedBox(height: Space.sm),
              InkWell(
                borderRadius: BorderRadius.circular(Radii.sm),
                onTap: () => context.push(Routes.collector(auction.auctioneerId, name: auction.auctioneerName)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.xxs),
                  child: Row(
                    children: [
                      UserAvatar(name: auction.auctioneerName!, size: 28),
                      const SizedBox(width: Space.xs),
                      Expanded(
                        child: Text(
                          '${l10n.auctioneer} · ${auction.auctioneerName}',
                          style: context.text.bodyMedium?.copyWith(color: brand.muted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, size: 18, color: brand.muted),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: Space.lg),
            if (!live)
              _Notice(icon: Icons.lock_clock_outlined, text: l10n.auctionClosedNotice)
            else if (isOwner)
              _Notice(icon: Icons.info_outline, text: l10n.ownAuction)
            else if (user == null)
              BusyButton(
                label: l10n.signInToParticipate,
                icon: Icons.login,
                onPressed: () => context.push(Routes.login),
              )
            else
              BusyButton(label: l10n.placeBid, icon: Icons.gavel, onPressed: () => _bid(context, ref)),
            const SizedBox(height: Space.xs),
            OutlinedButton.icon(
              onPressed: () => context.push(Routes.overTabs(Routes.collectible(auction.collectibleId))),
              icon: const Icon(Icons.inventory_2_outlined),
              label: Text(l10n.actionViewRecord),
            ),
            if (isOwner && live && auction.bidCount == 0) ...[
              const SizedBox(height: Space.xs),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: brand.danger),
                onPressed: () => _cancel(context, ref),
                icon: const Icon(Icons.cancel_outlined),
                label: Text(l10n.cancelAuction),
              ),
            ],
          ],
        );

        return ListView(
          padding: EdgeInsets.fromLTRB(
            Space.gutter,
            Space.xs,
            Space.gutter,
            Space.xxl + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: image),
                  const SizedBox(width: Space.xl),
                  Expanded(child: info),
                ],
              )
            else ...[
              image,
              const SizedBox(height: Space.lg),
              info,
            ],
            const SizedBox(height: Space.xl),
            Text(l10n.bidHistory, style: context.text.titleMedium),
            const SizedBox(height: Space.xs),
            if (auction.bids.isEmpty)
              Text(l10n.noBids, style: context.text.bodyMedium?.copyWith(color: brand.muted))
            else
              for (final (index, bid) in auction.bids.indexed)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: Space.sm),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: brand.line)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        index == 0 ? Icons.emoji_events_outlined : Icons.circle_outlined,
                        size: index == 0 ? 20 : 10,
                        color: index == 0 ? brand.accent : brand.line,
                      ),
                      const SizedBox(width: Space.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              bid.bidderName ?? '—',
                              style: context.text.titleSmall,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (bid.createdAt != null)
                              Text(
                                formatDateTime(bid.createdAt!, context.languageCode),
                                style: context.text.bodySmall?.copyWith(color: brand.muted),
                              ),
                          ],
                        ),
                      ),
                      Text(
                        context.money(bid.amount),
                        style: context.text.titleSmall?.copyWith(color: index == 0 ? brand.accentStrong : brand.ink),
                      ),
                    ],
                  ),
                ),
          ],
        );
      },
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, this.emphasis = false});
  final String label;
  final String value;
  final bool emphasis;

  @override
  Widget build(BuildContext context) {
    final brand = context.brand;
    return Container(
      padding: const EdgeInsets.all(Space.sm),
      decoration: BoxDecoration(
        color: brand.surfaceRaised,
        borderRadius: BorderRadius.circular(Radii.sm),
        border: Border.all(color: emphasis ? brand.accent.withValues(alpha: 0.5) : brand.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: context.text.bodySmall?.copyWith(color: brand.muted)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: context.text.titleLarge?.copyWith(color: emphasis ? brand.accentStrong : brand.ink),
            ),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final brand = context.brand;
    return Container(
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(
        color: brand.surface,
        borderRadius: BorderRadius.circular(Radii.sm),
        border: Border.all(color: brand.line),
      ),
      child: Row(
        children: [
          Icon(icon, color: brand.muted),
          const SizedBox(width: Space.sm),
          Expanded(child: Text(text, style: context.text.bodyMedium)),
        ],
      ),
    );
  }
}

class _BidSheet extends ConsumerStatefulWidget {
  const _BidSheet({required this.auction});
  final Auction auction;

  @override
  ConsumerState<_BidSheet> createState() => _BidSheetState();
}

class _BidSheetState extends ConsumerState<_BidSheet> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(text: _asText(widget.auction.minimumNextBid()));
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  /// Whole amounts without decimals; a starting price with cents keeps them.
  static String _asText(double amount) => amount.toStringAsFixed(amount == amount.roundToDouble() ? 0 : 2);

  String? _validate(String? value) {
    final l10n = context.l10n;
    final amount = Validators.parseAmount(value);
    if (amount == null || amount <= 0) return l10n.errPositive;
    if (widget.auction.acceptsAmount(amount)) return null;
    final price = context.money(widget.auction.currentPrice);
    return widget.auction.bidCount == 0 ? l10n.bidAtLeast(price) : l10n.bidMustExceed(price);
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final l10n = context.l10n;
    final amount = Validators.parseAmount(_amount.text)!;
    final ok = await confirmDialog(
      context,
      title: l10n.confirmBidTitle,
      body: l10n.confirmBidBody(context.money(amount)),
      confirmLabel: l10n.placeBid,
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(auctionRepositoryProvider).placeBid(widget.auction.id, amount);
      if (mounted) Navigator.of(context).pop(amount);
    } catch (error) {
      if (mounted) setState(() => _error = describeError(error, l10n));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final brand = context.brand;
    final minimum = widget.auction.minimumNextBid();
    // From the current price to the next round amount; before the first bid there is no gap.
    final gap = minimum > widget.auction.currentPrice ? minimum - widget.auction.currentPrice : widget.auction.bidStep;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, Space.xl),
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.placeBid, style: context.text.titleLarge),
              const SizedBox(height: Space.xxs),
              Text(
                '${l10n.currentBid}: ${context.money(widget.auction.currentPrice)}',
                style: context.text.bodyMedium?.copyWith(color: brand.muted),
              ),
              const SizedBox(height: Space.md),
              TextFormField(
                controller: _amount,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                decoration: InputDecoration(
                  labelText: l10n.bidAmount,
                  prefixText: 'S/ ',
                  helperText: l10n.minBid(context.money(minimum)),
                ),
                validator: _validate,
                onFieldSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: Space.xs),
              Wrap(
                spacing: Space.xs,
                children: [
                  for (final step in [1, 2, 5])
                    ActionChip(
                      label: Text('+ ${context.money(gap * step)}'),
                      onPressed: () => _amount.text = _asText(widget.auction.currentPrice + gap * step),
                    ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: Space.sm),
                Semantics(
                  liveRegion: true,
                  child: Text(_error!, style: context.text.bodySmall?.copyWith(color: brand.danger)),
                ),
              ],
              const SizedBox(height: Space.lg),
              BusyButton(label: l10n.placeBid, icon: Icons.gavel, busy: _busy, onPressed: _submit),
            ],
          ),
        ),
      ),
    );
  }
}
