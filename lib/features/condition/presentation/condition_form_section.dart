import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/media/image_pipeline.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/kit.dart' show AppCard;
import '../../../core/widgets/ui.dart';
import '../application/condition_draft.dart';
import '../application/condition_photo.dart';
import '../domain/condition_models.dart';
import 'condition_labels.dart';
import 'price_estimate_block.dart';

/// HU11, in the publish form: off by default. Turned on, it takes five photos and shows the score
/// the AI gives them, read-only. Nothing here can stop the piece from being published without one.
class ConditionFormSection extends ConsumerWidget {
  const ConditionFormSection({super.key, this.locked = false});

  /// While the piece is being published.
  final bool locked;

  Future<void> _choosePhoto(BuildContext context, WidgetRef ref, int index) async {
    FocusScope.of(context).unfocus();
    final l10n = context.l10n;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: Text(l10n.scanCamera),
                onTap: () => Navigator.pop(context, ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: Text(l10n.scanGallery),
                onTap: () => Navigator.pop(context, ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null || !context.mounted) return;
    // Held on to before the wait: the form may be gone when the camera returns.
    final draft = ref.read(conditionDraftProvider.notifier);
    try {
      final bytes = await ref.read(conditionPhotoProvider)(source);
      if (bytes != null && context.mounted) draft.setPhoto(index, bytes);
    } on PickException catch (error) {
      if (context.mounted && error.reason == PickFailure.permissionDenied) {
        showToast(
          context,
          source == ImageSource.camera ? l10n.permissionCameraDenied : l10n.permissionGalleryDenied,
          error: true,
        );
      }
    } on ImageProcessingException catch (error) {
      if (!context.mounted) return;
      showToast(
        context,
        error.reason == ImageProcessingFailure.tooLarge ? l10n.imageTooLarge : l10n.imageUnreadable,
        error: true,
      );
    } catch (_) {
      if (context.mounted) showToast(context, l10n.imageUnreadable, error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final brand = context.brand;
    final muted = context.text.bodySmall?.copyWith(color: brand.muted);
    final draft = ref.watch(conditionDraftProvider);
    final controller = ref.read(conditionDraftProvider.notifier);
    final frozen = locked || draft.assessing;

    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: Space.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            key: const Key('condition-switch'),
            value: draft.enabled,
            // Stays usable while waiting: it is the way out of a slow assessment.
            onChanged: locked ? null : controller.setEnabled,
            title: Text(l10n.conditionSwitch),
            subtitle: draft.enabled ? null : Text(l10n.conditionSwitchOff),
          ),
          if (draft.enabled)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.md, Space.xs, Space.md, Space.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(l10n.conditionRulesTitle, style: context.text.titleSmall),
                  const SizedBox(height: Space.xxs),
                  for (final rule in [
                    l10n.conditionRuleSharp,
                    l10n.conditionRuleLight,
                    l10n.conditionRuleAngles,
                    l10n.conditionRuleClear,
                  ])
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.check_rounded, size: 18, color: brand.success),
                          const SizedBox(width: Space.xs),
                          Expanded(child: Text(rule, style: context.text.bodySmall)),
                        ],
                      ),
                    ),
                  const SizedBox(height: Space.xs),
                  Text(l10n.conditionDisclaimer, style: context.text.bodySmall),
                  const SizedBox(height: Space.xxs),
                  Text(l10n.conditionPhotosNote, style: muted),
                  const SizedBox(height: Space.sm),
                  Wrap(
                    spacing: Space.xs,
                    runSpacing: Space.xs,
                    children: [
                      for (var index = 0; index < conditionPhotoCount; index++)
                        _Slot(
                          index: index,
                          bytes: draft.photos[index],
                          onChoose: frozen ? null : () => _choosePhoto(context, ref, index),
                          onRemove: frozen ? null : () => controller.setPhoto(index, null),
                        ),
                    ],
                  ),
                  const SizedBox(height: Space.xs),
                  Text(l10n.conditionCounter(draft.photoCount), style: context.text.labelLarge),
                  if (draft.discarded) ...[
                    const SizedBox(height: Space.xs),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        l10n.conditionDiscarded,
                        style: context.text.bodySmall?.copyWith(color: brand.warning),
                      ),
                    ),
                  ],
                  if (draft.assessing) ...[
                    const SizedBox(height: Space.sm),
                    const LinearProgressIndicator(),
                    const SizedBox(height: Space.xs),
                    Text(l10n.conditionAssessing, style: context.text.bodySmall),
                    Text(l10n.conditionWait, style: muted),
                  ],
                  if (draft.error case final error?) ...[
                    const SizedBox(height: Space.sm),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        _failureText(error, context),
                        style: context.text.bodyMedium?.copyWith(color: brand.danger),
                      ),
                    ),
                    const SizedBox(height: Space.xxs),
                    Text(l10n.conditionCanPublishWithout, style: context.text.bodySmall),
                  ],
                  const SizedBox(height: Space.sm),
                  if (draft.result case final result?)
                    _Result(result: result)
                  else
                    BusyButton(
                      key: const Key('condition-assess'),
                      label: l10n.conditionAssess,
                      icon: Icons.auto_awesome_outlined,
                      outlined: true,
                      busy: draft.assessing,
                      onPressed: draft.isComplete && !locked ? controller.assess : null,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// An answer the app cannot use (outside the closed scale) is a failed assessment too.
  String _failureText(Object error, BuildContext context) =>
      error is ApiException && error.kind == ApiErrorKind.invalidResponse
      ? context.l10n.errConditionUnavailable
      : describeScanError(error, context.l10n);
}

/// One of the five photos: empty, or its picture with a way to replace or remove it.
class _Slot extends StatelessWidget {
  const _Slot({required this.index, required this.bytes, required this.onChoose, required this.onRemove});
  final int index;
  final Uint8List? bytes;
  final VoidCallback? onChoose;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final brand = context.brand;
    final label = l10n.conditionSlot(index + 1);
    final photo = bytes;
    return SizedBox.square(
      dimension: 92,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Material(
            color: brand.surfaceRaised,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Radii.sm),
              side: BorderSide(color: brand.line),
            ),
            child: Semantics(
              button: true,
              label: label,
              excludeSemantics: true,
              onTap: onChoose,
              child: InkWell(
                key: Key('condition-slot-${index + 1}'),
                onTap: onChoose,
                child: photo == null
                    ? Padding(
                        padding: const EdgeInsets.all(Space.xxs),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.add_a_photo_outlined, color: brand.muted),
                              const SizedBox(height: Space.xxs),
                              Text(label, style: context.text.labelSmall),
                            ],
                          ),
                        ),
                      )
                    : Ink.image(
                        image: ResizeImage(MemoryImage(photo), width: 276),
                        fit: BoxFit.cover,
                        onImageError: (_, _) {},
                      ),
              ),
            ),
          ),
          if (photo != null)
            Positioned(
              right: 0,
              top: 0,
              child: IconButton.filledTonal(
                key: Key('condition-remove-${index + 1}'),
                visualDensity: VisualDensity.compact,
                tooltip: l10n.conditionRemoveSlot(index + 1),
                iconSize: 16,
                onPressed: onRemove,
                icon: const Icon(Icons.close),
              ),
            ),
        ],
      ),
    );
  }
}

/// The score as text only: there is nothing here to edit.
class _Result extends StatelessWidget {
  const _Result({required this.result});
  final ConditionAssessment result;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final brand = context.brand;
    final muted = context.text.bodySmall?.copyWith(color: brand.muted);
    return Semantics(
      liveRegion: true,
      child: AppCard(
        key: const Key('condition-result'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: InfoChip(label: l10n.conditionAssessed, icon: Icons.auto_awesome_outlined, color: brand.info),
            ),
            const SizedBox(height: Space.xs),
            Text(conditionScoreLine(l10n, result.score), style: context.text.titleLarge),
            if (result.observations case final observations?) ...[
              const SizedBox(height: Space.xs),
              Text(observations, style: context.text.bodyMedium),
            ],
            const SizedBox(height: Space.sm),
            if (result.price case final price?)
              PriceEstimateBlock(price: price)
            else
              Text(l10n.conditionNoPrice, style: muted),
            const SizedBox(height: Space.sm),
            Text(l10n.conditionScale, style: muted),
            const SizedBox(height: Space.xxs),
            Text(l10n.conditionLocked, style: muted),
          ],
        ),
      ),
    );
  }
}
