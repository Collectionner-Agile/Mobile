import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_router.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/widgets/kit.dart' show AppCard;
import '../../../core/widgets/ui.dart';
import '../../catalog/domain/catalog_models.dart';

/// HU07 on a piece's page: proposing an exchange for another collector's free piece, or saying why
/// it cannot be done. A piece offered in a pending exchange says what that blocks.
class PieceExchangePanel extends StatelessWidget {
  const PieceExchangePanel({super.key, required this.item, required this.isOwner, required this.onPropose});
  final Collectible item;
  final bool isOwner;
  final VoidCallback onPropose;

  /// Whether there is anything to say about [item].
  static bool applies(Collectible item, {required bool isOwner}) => !isOwner || item.exchangeId != null;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final brand = context.brand;
    final muted = context.text.bodySmall?.copyWith(color: brand.muted);
    if (item.exchangeId case final exchangeId?) {
      return AppCard(
        key: const Key('piece-in-exchange'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: InfoChip(label: l10n.pieceInExchangeTitle, icon: Icons.swap_horiz_rounded, color: brand.warning),
            ),
            const SizedBox(height: Space.xs),
            Text(isOwner ? l10n.pieceInExchangeOwner : l10n.pieceInExchangeOther, style: context.text.bodyMedium),
            // The owner is the one who proposed it, so the proposal is theirs to open.
            if (isOwner) ...[
              const SizedBox(height: Space.sm),
              OutlinedButton.icon(
                onPressed: () => context.push(Routes.exchange(exchangeId)),
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: Text(l10n.viewExchange),
              ),
            ],
          ],
        ),
      );
    }
    if (item.isInProcess) {
      final listed = item.saleId != null || item.auctionId != null;
      return Text(listed ? l10n.pieceNotForExchange : l10n.pieceCommitted, style: muted);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BusyButton(
          key: const Key('exchange-propose'),
          label: l10n.proposeExchange,
          icon: Icons.swap_horiz_rounded,
          outlined: true,
          onPressed: onPropose,
        ),
        const SizedBox(height: Space.xxs),
        Text(l10n.proposeExchangeNote, style: muted),
      ],
    );
  }
}
