import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/media/local_file.dart';
import '../../../app/providers.dart';
import '../../../app/router/app_router.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/media/image_pipeline.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/ui.dart';
import '../../communities/application/community_providers.dart';
import '../../condition/application/condition_draft.dart';
import '../../condition/presentation/condition_form_section.dart';
import '../../recognition/application/scan_history.dart';
import '../application/catalog_providers.dart';
import '../domain/catalog_models.dart';

/// Values carried over from a recognition result, so a scanned object that is
/// not in the catalogue can be registered without retyping.
class PublishPrefill {
  const PublishPrefill({
    this.name,
    this.category,
    this.description,
    this.photoPath,
    this.photoQuarterTurns = 0,
    this.analysisId,
  });
  final String? name;
  final String? category;
  final String? description;
  final String? photoPath;

  /// Rotation the user applied to [photoPath] in the scanner.
  final int photoQuarterTurns;

  /// Recognition analysis that proposed this piece; sent with the new listing.
  final String? analysisId;
}

/// The piece's form: registers a new one, or corrects [editing].
class PublishCollectibleScreen extends ConsumerStatefulWidget {
  const PublishCollectibleScreen({super.key, this.prefill, this.editing});
  final PublishPrefill? prefill;

  /// The published piece being corrected. Its photos are managed from its page, and it stays in
  /// its community.
  final Collectible? editing;

  @override
  ConsumerState<PublishCollectibleScreen> createState() => _PublishCollectibleScreenState();
}

class _PublishCollectibleScreenState extends ConsumerState<PublishCollectibleScreen> {
  static const _maxPhotos = 5;

  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.editing?.name ?? widget.prefill?.name);
  late final _description = TextEditingController(text: widget.editing?.description ?? widget.prefill?.description);
  late final _value = TextEditingController(text: _amountText(widget.editing?.value));
  late final _category = TextEditingController(text: widget.editing?.category ?? widget.prefill?.category);
  late final _year = TextEditingController(text: widget.editing?.eraYear?.toString());
  final _categoryFocus = FocusNode();
  int? _communityId;
  late final List<String> _photos = [?widget.prefill?.photoPath];
  // Rotation chosen in the scanner for the carried-over photo; others are upright.
  late final Map<String, int> _turns = {?widget.prefill?.photoPath: widget.prefill?.photoQuarterTurns ?? 0};
  bool _busy = false;

  String? get _analysisId {
    final id = widget.prefill?.analysisId;
    return id == null || id.isEmpty ? null : id;
  }

  String? _progress;
  String? _error;

  static String? _amountText(double? amount) => amount?.toStringAsFixed(amount == amount.truncateToDouble() ? 0 : 2);

  String? get _typedCategory => _category.text.trim().isEmpty ? null : _category.text.trim();

  Future<void> _saveChanges(Collectible piece) async {
    await ref
        .read(catalogRepositoryProvider)
        .update(
          piece.id,
          name: _name.text.trim(),
          description: _description.text.trim(),
          value: Validators.parseAmount(_value.text)!,
          category: _typedCategory,
          eraYear: int.tryParse(_year.text.trim()),
        );
    if (!mounted) return;
    ref
      ..invalidate(collectibleProvider(piece.id))
      ..invalidate(collectiblesProvider);
    showToast(context, context.l10n.itemUpdated);
    context.canPop() ? context.pop() : context.go(Routes.collectible(piece.id));
  }

  @override
  void dispose() {
    for (final controller in [_name, _description, _value, _category, _year]) {
      controller.dispose();
    }
    _categoryFocus.dispose();
    super.dispose();
  }

  Future<void> _addPhotos(ImageSource source) async {
    final l10n = context.l10n;
    try {
      final picker = ImageSourcePicker();
      if (source == ImageSource.gallery) {
        final picked = await picker.pickMany(limit: _maxPhotos - _photos.length);
        setState(() => _photos.addAll(picked.map((p) => p.path).take(_maxPhotos - _photos.length)));
      } else {
        final picked = await picker.pick(ImageSource.camera);
        if (picked != null) setState(() => _photos.add(picked.path));
      }
    } on PickException {
      if (mounted) {
        showToast(
          context,
          source == ImageSource.camera ? l10n.permissionCameraDenied : l10n.permissionGalleryDenied,
          error: true,
        );
      }
    } catch (error) {
      if (mounted) showToast(context, l10n.imageUnreadable, error: true);
    }
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) return;
    final l10n = context.l10n;
    setState(() {
      _busy = true;
      _error = null;
      _progress = null;
    });
    final catalog = ref.read(catalogRepositoryProvider);
    try {
      if (widget.editing case final piece?) {
        await _saveChanges(piece);
        return;
      }
      final created = await catalog.create(
        name: _name.text.trim(),
        description: _description.text.trim(),
        value: Validators.parseAmount(_value.text)!,
        communityId: _communityId!,
        category: _typedCategory,
        eraYear: int.tryParse(_year.text.trim()),
        recognitionAnalysisId: _analysisId,
        conditionAssessmentId: ref.read(conditionDraftProvider).assessmentId,
      );
      if (_analysisId case final scanned?) {
        // Only the history's memory: a failure here must not fail a piece that already exists.
        unawaited(ref.read(scanHistoryProvider.notifier).markPublished(scanned, created.id).catchError((Object _) {}));
      }
      var failed = 0;
      for (var i = 0; i < _photos.length; i++) {
        if (mounted) setState(() => _progress = '${l10n.uploadingPhoto} ${l10n.photoCount(i + 1, _photos.length)}');
        try {
          final bytes = await prepareJpeg(_photos[i], quarterTurns: _turns[_photos[i]] ?? 0);
          await catalog.uploadPhoto(created.id, bytes);
        } catch (_) {
          failed++;
        }
      }
      ref
        ..invalidate(collectiblesProvider)
        ..invalidate(myCommunitiesProvider);
      if (!mounted) return;
      showToast(context, failed == 0 ? l10n.publishSuccess : l10n.publishPhotosFailed(failed), error: failed > 0);
      context.go(Routes.collectible(created.id));
    } catch (error) {
      if (!mounted) return;
      // HU11: drop a score the server will not take, so the next try can go without it.
      if (error is ApiException && error.errorCode == 'CONDITION_ASSESSMENT_INVALID') {
        ref.read(conditionDraftProvider.notifier).dropResult();
      }
      setState(() => _error = describeError(error, l10n));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final brand = context.brand;
    final validators = Validators(l10n);
    final editing = widget.editing != null;
    final categories = ref.watch(categorySuggestionsProvider);
    // Only for a new piece: a published score never changes. Watching it here keeps the draft
    // alive for as long as the form.
    final condition = editing ? const ConditionDraft() : ref.watch(conditionDraftProvider);

    return Scaffold(
      appBar: AppBar(title: Text(editing ? l10n.editItem : l10n.publishTitle)),
      body: SafeArea(
        top: false,
        child: Form(
          key: _form,
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(Space.gutter, Space.xs, Space.gutter, Space.xxl),
            children: [
              ContentWidth(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      editing ? l10n.editIntro : l10n.publishIntro,
                      style: context.text.bodyMedium?.copyWith(color: brand.muted),
                    ),
                    const SizedBox(height: Space.lg),
                    if (!editing) ...[
                      Text(l10n.photos, style: context.text.labelLarge),
                      const SizedBox(height: Space.xs),
                      SizedBox(
                        height: 92 + 24 * (MediaQuery.textScalerOf(context).scale(1) - 1).clamp(0.0, 2.0),
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            for (var i = 0; i < _photos.length; i++)
                              Padding(
                                padding: const EdgeInsets.only(right: Space.xs),
                                child: Stack(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(Radii.sm),
                                      child: RotatedBox(
                                        quarterTurns: _turns[_photos[i]] ?? 0,
                                        child: localImage(
                                          _photos[i],
                                          width: 92,
                                          height: 92,
                                          fit: BoxFit.cover,
                                          cacheWidth: 276,
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      right: 0,
                                      top: 0,
                                      child: IconButton.filledTonal(
                                        visualDensity: VisualDensity.compact,
                                        tooltip: l10n.delete,
                                        iconSize: 16,
                                        onPressed: _busy ? null : () => setState(() => _photos.removeAt(i)),
                                        icon: const Icon(Icons.close),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (_photos.length < _maxPhotos) ...[
                              _AddTile(
                                icon: Icons.photo_camera_outlined,
                                label: l10n.scanCamera,
                                onTap: _busy ? null : () => _addPhotos(ImageSource.camera),
                              ),
                              const SizedBox(width: Space.xs),
                              _AddTile(
                                icon: Icons.photo_library_outlined,
                                label: l10n.scanGallery,
                                onTap: _busy ? null : () => _addPhotos(ImageSource.gallery),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: Space.lg),
                    ],
                    TextFormField(
                      controller: _name,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.next,
                      maxLength: 150,
                      decoration: InputDecoration(labelText: l10n.fieldName, counterText: ''),
                      validator: (value) => validators.minLength(value, 3),
                    ),
                    const SizedBox(height: Space.md),
                    TextFormField(
                      controller: _description,
                      textCapitalization: TextCapitalization.sentences,
                      minLines: 3,
                      maxLines: 8,
                      maxLength: 2000,
                      decoration: InputDecoration(labelText: l10n.fieldDescription, alignLabelWithHint: true),
                      validator: (value) => validators.minLength(value, 10),
                    ),
                    const SizedBox(height: Space.md),
                    TextFormField(
                      controller: _value,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: l10n.fieldValue,
                        helperText: l10n.fieldValueHelp,
                        prefixText: 'S/ ',
                      ),
                      validator: validators.nonNegativeAmount,
                    ),
                    const SizedBox(height: Space.md),
                    RawAutocomplete<String>(
                      textEditingController: _category,
                      focusNode: _categoryFocus,
                      optionsBuilder: (value) =>
                          categories.where((category) => category.toLowerCase().contains(value.text.toLowerCase())),
                      fieldViewBuilder: (context, controller, focusNode, onSubmit) => TextFormField(
                        controller: controller,
                        focusNode: focusNode,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(labelText: '${l10n.fieldCategory} · ${l10n.optional}'),
                      ),
                      optionsViewBuilder: (context, onSelected, options) => Align(
                        alignment: Alignment.topLeft,
                        child: Material(
                          elevation: 2,
                          color: brand.surfaceRaised,
                          borderRadius: BorderRadius.circular(Radii.sm),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 220, maxWidth: 360),
                            child: ListView(
                              padding: EdgeInsets.zero,
                              shrinkWrap: true,
                              children: [
                                for (final option in options)
                                  ListTile(title: Text(option), onTap: () => onSelected(option)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: Space.md),
                    TextFormField(
                      controller: _year,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                      decoration: InputDecoration(labelText: '${l10n.fieldYear} · ${l10n.optional}'),
                      validator: validators.optionalYear,
                    ),
                    if (!editing) ...[
                      const SizedBox(height: Space.md),
                      switch (ref.watch(communitiesProvider)) {
                        AsyncValue(:final value?) when value.isEmpty => Text(
                          l10n.noCommunitiesAvailable,
                          style: context.text.bodyMedium?.copyWith(color: brand.danger),
                        ),
                        AsyncValue(:final value?) => DropdownButtonFormField<int>(
                          initialValue: _communityId,
                          isExpanded: true,
                          decoration: InputDecoration(labelText: l10n.fieldCommunity),
                          hint: Text(l10n.chooseCommunity),
                          items: [
                            for (final community in value)
                              DropdownMenuItem(
                                value: community.id,
                                child: Text(community.name, overflow: TextOverflow.ellipsis),
                              ),
                          ],
                          onChanged: (value) => setState(() => _communityId = value),
                          validator: (value) => value == null ? l10n.errRequired : null,
                        ),
                        AsyncValue(:final error?) => ErrorState(
                          error: error,
                          onRetry: () => ref.invalidate(communitiesProvider),
                        ),
                        _ => const Skeleton(height: 52, radius: Radii.sm),
                      },
                      const SizedBox(height: Space.lg),
                      ConditionFormSection(locked: _busy),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: Space.md),
                      Semantics(
                        liveRegion: true,
                        child: Text(_error!, style: context.text.bodyMedium?.copyWith(color: brand.danger)),
                      ),
                    ],
                    const SizedBox(height: Space.xl),
                    if (_progress != null) ...[
                      Text(_progress!, style: context.text.bodySmall?.copyWith(color: brand.muted)),
                      const SizedBox(height: Space.xs),
                    ],
                    if (condition.enabled && condition.result == null && !condition.assessing) ...[
                      Text(l10n.conditionNoScoreYet, style: context.text.bodySmall?.copyWith(color: brand.muted)),
                      const SizedBox(height: Space.xs),
                    ],
                    BusyButton(
                      label: editing ? l10n.saveChanges : l10n.publishSubmit,
                      icon: editing ? Icons.check : Icons.inventory_2_outlined,
                      busy: _busy,
                      // While a score is on its way, publishing waits for it or for the switch.
                      onPressed: condition.enabled && condition.assessing ? null : _submit,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final brand = context.brand;
    return SizedBox(
      width: 92,
      child: Material(
        color: brand.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.sm),
          side: BorderSide(color: brand.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.sm),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(Space.xxs),
            // The strip height already grows with text size; scaleDown covers
            // the remaining extreme combinations instead of clipping.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, color: brand.muted),
                  const SizedBox(height: Space.xxs),
                  Text(
                    label,
                    style: context.text.labelSmall?.copyWith(fontFamily: null, letterSpacing: 0),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
