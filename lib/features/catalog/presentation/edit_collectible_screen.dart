import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/ui.dart';
import '../../auth/application/session_controller.dart';
import '../application/catalog_providers.dart';
import '../domain/catalog_models.dart';
import 'publish_collectible_screen.dart';

/// Opens the form on a published piece, for its owner and while it is free to change.
class EditCollectibleScreen extends ConsumerWidget {
  const EditCollectibleScreen({super.key, required this.id});
  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(currentUserProvider)?.id;
    return AsyncSwitch<Collectible>(
      value: ref.watch(collectibleProvider(id)),
      onRetry: () => ref.invalidate(collectibleProvider(id)),
      loading: Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      ),
      data: (piece) {
        final l10n = context.l10n;
        final blocked = piece.ownerId != userId
            ? l10n.editNotOwner
            : piece.exchangeId != null
            ? l10n.editInExchange
            : piece.isInProcess
            ? l10n.editInProcess
            : null;
        if (blocked == null) return PublishCollectibleScreen(editing: piece);
        return Scaffold(
          appBar: AppBar(title: Text(l10n.editItem)),
          body: EmptyState(message: blocked, icon: Icons.lock_outline),
        );
      },
    );
  }
}
