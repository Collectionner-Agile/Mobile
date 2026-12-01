import 'package:flutter/material.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/media/artwork.dart';
import '../../../core/widgets/collectible_image.dart';
import '../../../core/widgets/ui.dart';
import '../domain/exchange_models.dart';

/// How an exchange's status is named and marked.
class ExchangeStatusChip extends StatelessWidget {
  const ExchangeStatusChip({super.key, required this.status});
  final ExchangeStatus status;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final brand = context.brand;
    final (label, color, icon) = switch (status) {
      ExchangeStatus.pending => (l10n.exchangePending, brand.warning, Icons.hourglass_top_rounded),
      ExchangeStatus.accepted => (l10n.exchangeAccepted, brand.success, Icons.verified_outlined),
      ExchangeStatus.rejected => (l10n.exchangeRejected, brand.danger, Icons.close_rounded),
      ExchangeStatus.cancelled => (l10n.exchangeCancelled, brand.muted, Icons.block_outlined),
    };
    return InfoChip(label: label, icon: icon, color: color);
  }
}

/// The picture of one side of an exchange.
class ExchangeThumbnail extends StatelessWidget {
  const ExchangeThumbnail({super.key, required this.piece, this.size = 56});
  final ExchangePiece piece;
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(Radii.sm),
    child: SizedBox.square(
      dimension: size,
      child: ColoredBox(
        color: context.brand.surfaceMuted,
        child: CollectibleImage(
          artworkFor(name: piece.name, url: piece.imageUrl),
          cacheWidth: size * 2,
        ),
      ),
    ),
  );
}
