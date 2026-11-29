import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/ui.dart';
import '../../auth/application/session_controller.dart';
import '../application/community_providers.dart';
import '../domain/community_models.dart';
import 'community_forms.dart';

/// Opens the community form on an existing community, for its founder.
class EditCommunityScreen extends ConsumerWidget {
  const EditCommunityScreen({super.key, required this.id});
  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(currentUserProvider)?.id;
    return AsyncSwitch<Community>(
      value: ref.watch(communityProvider(id)),
      onRetry: () => ref.invalidate(communityProvider(id)),
      loading: Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      ),
      data: (community) => userId != null && community.founderId == userId
          ? CreateCommunityScreen(editing: community)
          : Scaffold(
              appBar: AppBar(title: Text(context.l10n.editCommunity)),
              body: EmptyState(message: context.l10n.editCommunityNotFounder, icon: Icons.lock_outline),
            ),
    );
  }
}
