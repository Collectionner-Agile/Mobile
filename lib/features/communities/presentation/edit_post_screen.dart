import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/formatters.dart';
import '../../../core/widgets/ui.dart';
import '../../auth/application/session_controller.dart';
import '../application/community_providers.dart';
import '../domain/community_models.dart';
import 'community_forms.dart';

/// Opens the note form on a published note, for its author.
class EditPostScreen extends ConsumerWidget {
  const EditPostScreen({super.key, required this.id});
  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(currentUserProvider)?.id;
    return AsyncSwitch<Post>(
      value: ref.watch(postProvider(id)),
      onRetry: () => ref.invalidate(postProvider(id)),
      loading: Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      ),
      data: (note) => note.authorId == userId
          ? CreatePostScreen(communityId: note.communityId ?? 0, editing: note)
          : Scaffold(
              appBar: AppBar(title: Text(context.l10n.editPost)),
              body: EmptyState(message: context.l10n.editPostNotAuthor, icon: Icons.lock_outline),
            ),
    );
  }
}
