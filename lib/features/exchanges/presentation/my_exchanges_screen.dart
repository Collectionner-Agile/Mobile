import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_router.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/widgets/kit.dart';
import '../../../core/widgets/ui.dart';
import '../../auth/application/session_controller.dart';
import '../application/exchange_providers.dart';
import '../domain/exchange_models.dart';
import 'exchange_widgets.dart';

/// HU07: the signed-in user's proposals, the ones received and the ones sent, each with where it
/// stands. Answering happens on the proposal's own page.
class MyExchangesScreen extends ConsumerStatefulWidget {
  const MyExchangesScreen({super.key});

  @override
  ConsumerState<MyExchangesScreen> createState() => _MyExchangesScreenState();
}

class _MyExchangesScreenState extends ConsumerState<MyExchangesScreen> {
  bool _sent = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final userId = ref.watch(currentUserProvider)?.id;
    final role = _sent ? ExchangeRole.proposer : ExchangeRole.recipient;
    final exchanges = ref
        .watch(myExchangesProvider)
        .whenData(
          (all) => [
            for (final exchange in all)
              if (exchange.roleOf(userId) == role) exchange,
          ],
        );
    return Scaffold(
      appBar: AppBar(title: Text(l10n.myExchangesTitle)),
      body: RefreshIndicator(
        // The other side answers from their own phone.
        onRefresh: () => ref.refresh(myExchangesProvider.future).then((_) {}, onError: (_) {}),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            Space.gutter,
            Space.xs,
            Space.gutter,
            Space.xxl + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            ContentWidth(
              child: SegmentedTabs(
                labels: [l10n.exchangesReceived, l10n.exchangesSent],
                index: _sent ? 1 : 0,
                onChanged: (index) => setState(() => _sent = index == 1),
              ),
            ),
            const SizedBox(height: Space.md),
            AsyncSwitch(
              value: exchanges,
              onRetry: () => ref.invalidate(myExchangesProvider),
              data: (list) => list.isEmpty
                  ? EmptyState(
                      icon: Icons.swap_horiz_rounded,
                      message: _sent ? l10n.exchangesEmptySent : l10n.exchangesEmptyReceived,
                      body: _sent ? l10n.exchangesEmptySentBody : l10n.exchangesEmptyReceivedBody,
                      actionLabel: l10n.navCatalog,
                      onAction: () => context.go(Routes.catalog),
                    )
                  : Column(
                      children: [
                        for (final exchange in list)
                          Padding(
                            padding: const EdgeInsets.only(bottom: Space.sm),
                            child: ContentWidth(
                              child: _ExchangeRow(
                                exchange: exchange,
                                sent: _sent,
                                onTap: () => context.push(Routes.exchange(exchange.id)),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExchangeRow extends StatelessWidget {
  const _ExchangeRow({required this.exchange, required this.sent, required this.onTap});
  final Exchange exchange;
  final bool sent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final muted = context.text.bodySmall?.copyWith(color: context.brand.muted);
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(Space.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The piece I would receive: the other side's.
          ExchangeThumbnail(piece: sent ? exchange.requested : exchange.offered),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  sent ? l10n.exchangeTo(exchange.recipientName) : l10n.exchangeFrom(exchange.proposerName),
                  style: context.text.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  l10n.exchangeOfferedLine(exchange.offered.name),
                  style: muted,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  l10n.exchangeRequestedLine(exchange.requested.name),
                  style: muted,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: Space.xxs),
                ExchangeStatusChip(status: exchange.status),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
