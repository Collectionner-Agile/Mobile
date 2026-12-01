import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/network/api_exception.dart';
import '../domain/condition_models.dart';

/// How many photos an assessment takes, no more and no fewer.
const conditionPhotoCount = 5;

/// HU11: the optional condition score of the piece being published. Off until the person asks.
class ConditionDraft {
  const ConditionDraft({
    this.enabled = false,
    this.photos = const [null, null, null, null, null],
    this.assessing = false,
    this.result,
    this.error,
    this.discarded = false,
  });

  final bool enabled;

  /// The five slots, ready to upload.
  final List<Uint8List?> photos;
  final bool assessing;

  /// The score for exactly the photos in [photos]; it goes away when they change.
  final ConditionAssessment? result;
  final Object? error;

  /// A score was dropped because the photos changed.
  final bool discarded;

  int get photoCount => photos.whereType<Uint8List>().length;
  bool get isComplete => photoCount == conditionPhotoCount;

  /// What publishing sends: nothing unless the person asked for a score and has one.
  String? get assessmentId => enabled ? result?.id : null;
}

/// Lives as long as the publish form does.
final conditionDraftProvider = NotifierProvider.autoDispose<ConditionDraftController, ConditionDraft>(
  ConditionDraftController.new,
);

class ConditionDraftController extends Notifier<ConditionDraft> {
  CancelToken? _cancel;
  String? _idempotencyKey;

  @override
  ConditionDraft build() {
    ref.onDispose(() => _cancel?.cancel());
    return const ConditionDraft();
  }

  /// Turning it off gives up on a request in flight, so publishing is never held back.
  void setEnabled(bool enabled) {
    if (!enabled) _cancel?.cancel();
    state = ConditionDraft(enabled: enabled, photos: state.photos, result: state.result, discarded: state.discarded);
  }

  /// Puts [bytes] in a slot, or empties it. Either way the old score no longer applies.
  void setPhoto(int index, Uint8List? bytes) {
    _cancel?.cancel();
    _idempotencyKey = null;
    final photos = [...state.photos]..[index] = bytes;
    state = ConditionDraft(enabled: state.enabled, photos: photos, discarded: state.discarded || state.result != null);
  }

  /// Forgets a score the server will not take, keeping the photos.
  void dropResult() {
    _idempotencyKey = null;
    state = ConditionDraft(enabled: state.enabled, photos: state.photos);
  }

  Future<void> assess() async {
    if (!state.enabled || !state.isComplete || state.assessing) return;
    final photos = state.photos.whereType<Uint8List>().toList(growable: false);
    // A retry of the same photos reuses the key, as the scanner does.
    _idempotencyKey ??= _newKey();
    final cancel = CancelToken();
    _cancel = cancel;
    state = ConditionDraft(enabled: true, photos: state.photos, assessing: true);
    try {
      final result = await ref
          .read(recognitionRepositoryProvider)
          .assessCondition(photos, idempotencyKey: _idempotencyKey!, cancelToken: cancel);
      if (cancel.isCancelled || !ref.mounted) return;
      state = ConditionDraft(enabled: true, photos: state.photos, result: result);
    } catch (error) {
      if (cancel.isCancelled || !ref.mounted) return;
      if (error is ApiException && error.kind == ApiErrorKind.cancelled) return;
      state = ConditionDraft(enabled: true, photos: state.photos, error: error);
    }
  }

  static String _newKey() {
    final random = Random.secure();
    const alphabet = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return List.generate(32, (_) => alphabet[random.nextInt(alphabet.length)]).join();
  }
}
