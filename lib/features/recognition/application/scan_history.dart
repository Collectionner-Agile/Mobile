import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;

import '../../../core/media/local_file.dart';
import '../../../app/preferences.dart';
import '../../../app/providers.dart';
import '../domain/recognition_models.dart';

/// One past identification, kept on the device with a small thumbnail.
class ScanRecord {
  const ScanRecord({
    required this.id,
    required this.at,
    required this.detected,
    required this.status,
    this.name,
    this.category,
    this.thumbnail,
    this.collectibleId,
    this.auctionId,
    this.auctionOpen = false,
    this.fromServer = false,
    this.result,
    this.photoPath,
    this.quarterTurns = 0,
    this.publishedCollectibleId,
  });

  /// The whole answer, for scans made on this phone: it can be opened again.
  final Map<String, dynamic>? result;

  /// The photo that was analysed. It is a temporary file, so it may be gone.
  final String? photoPath;
  final int quarterTurns;

  /// The piece the user registered from this scan.
  final int? publishedCollectibleId;

  String? get reasonCode => result?['reason_code'] as String?;

  /// The stored answer, ready to show; null when only the summary is left.
  RecognitionResult? get restored {
    final stored = result;
    if (stored == null) return null;
    try {
      return RecognitionResult.fromJson(stored);
    } on Object {
      return null;
    }
  }

  ScanRecord published(int collectibleId) => ScanRecord(
    id: id,
    at: at,
    detected: detected,
    status: status,
    name: name,
    category: category,
    thumbnail: thumbnail,
    collectibleId: this.collectibleId,
    auctionId: auctionId,
    auctionOpen: auctionOpen,
    fromServer: fromServer,
    result: result,
    photoPath: photoPath,
    quarterTurns: quarterTurns,
    publishedCollectibleId: collectibleId,
  );

  final String id;
  final DateTime at;
  final bool detected;
  final PurchaseStatus status;
  final String? name;
  final String? category;

  /// `data:image/jpeg;base64,…` of a small copy of the photo.
  final String? thumbnail;
  final int? collectibleId;
  final int? auctionId;
  final bool auctionOpen;

  /// Came from the server's history (another phone, a reinstall), so there is
  /// no thumbnail on this device.
  final bool fromServer;

  factory ScanRecord.fromResult(
    RecognitionResult result, {
    String? thumbnail,
    String? photoPath,
    int quarterTurns = 0,
  }) {
    final match = result.catalogMatch;
    return ScanRecord(
      id: result.analysisId.isEmpty ? DateTime.now().microsecondsSinceEpoch.toString() : result.analysisId,
      at: result.analyzedAt ?? DateTime.now(),
      detected: result.detected,
      status: result.purchaseStatus,
      name: result.productName ?? match?.name,
      category: result.category ?? match?.category,
      thumbnail: thumbnail,
      collectibleId: match?.collectibleId,
      auctionId: match?.auctionId,
      auctionOpen: match?.auctionOpen ?? false,
      result: result.source.isEmpty ? null : result.toStoredJson(),
      photoPath: photoPath,
      quarterTurns: quarterTurns,
    );
  }

  factory ScanRecord.fromHistoryItem(RecognitionHistoryItem item) => ScanRecord(
    id: item.analysisId,
    at: item.analyzedAt ?? DateTime.now(),
    detected: item.detected,
    status: item.purchaseStatus,
    name: item.productName,
    category: item.category ?? item.catalogCategory,
    collectibleId: item.matchedCollectibleId ?? item.publishedCollectibleId,
    publishedCollectibleId: item.publishedCollectibleId,
    fromServer: true,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'at': at.toUtc().toIso8601String(),
    'detected': detected,
    'status': status.name,
    'name': name,
    'category': category,
    'thumbnail': thumbnail,
    'collectibleId': collectibleId,
    'auctionId': auctionId,
    'auctionOpen': auctionOpen,
    'fromServer': fromServer,
    'result': result,
    'photoPath': photoPath,
    'quarterTurns': quarterTurns,
    'publishedCollectibleId': publishedCollectibleId,
  };

  static ScanRecord? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final at = DateTime.tryParse(raw['at'] as String? ?? '');
    final id = raw['id'];
    if (at == null || id is! String) return null;
    return ScanRecord(
      id: id,
      at: at,
      detected: raw['detected'] == true,
      status: PurchaseStatus.values.firstWhere(
        (status) => status.name == raw['status'],
        orElse: () => PurchaseStatus.requiresVerification,
      ),
      name: raw['name'] as String?,
      category: raw['category'] as String?,
      thumbnail: raw['thumbnail'] as String?,
      collectibleId: raw['collectibleId'] as int?,
      auctionId: raw['auctionId'] as int?,
      auctionOpen: raw['auctionOpen'] == true,
      fromServer: raw['fromServer'] == true,
      result: raw['result'] is Map<String, dynamic> ? raw['result'] as Map<String, dynamic> : null,
      photoPath: raw['photoPath'] as String?,
      quarterTurns: raw['quarterTurns'] as int? ?? 0,
      publishedCollectibleId: raw['publishedCollectibleId'] as int?,
    );
  }
}

/// Past identifications, newest first, at most [limit] of them.
final scanHistoryProvider = NotifierProvider<ScanHistory, List<ScanRecord>>(ScanHistory.new);

class ScanHistory extends Notifier<List<ScanRecord>> {
  static const _key = 'pref.scanHistory';
  // Entries the user removed here, so a server sync does not bring them back.
  static const _hiddenKey = 'pref.scanHistoryHidden';
  static const _clearedAtKey = 'pref.scanHistoryClearedAt';
  static const limit = 30;
  static const _hiddenLimit = 200;

  @override
  List<ScanRecord> build() {
    final raw = ref.read(sharedPreferencesProvider).getString(_key);
    if (raw == null) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return list.map(ScanRecord.fromJson).whereType<ScanRecord>().toList(growable: false);
    } on FormatException {
      return const [];
    }
  }

  /// Adds a finished analysis with a thumbnail of [photoPath].
  Future<void> record(RecognitionResult result, {String? photoPath, int quarterTurns = 0}) async {
    String? thumbnail;
    if (photoPath != null) {
      try {
        thumbnail = await makeThumbnail(photoPath, quarterTurns: quarterTurns);
      } on Object {
        thumbnail = null;
      }
    }
    final entry = ScanRecord.fromResult(result, thumbnail: thumbnail, photoPath: photoPath, quarterTurns: quarterTurns);
    await _save([entry, ...state.where((record) => record.id != entry.id)].take(limit).toList());
  }

  /// Remembers that this scan ended in a registered piece, so it is not registered twice.
  Future<void> markPublished(String analysisId, int collectibleId) async {
    if (!state.any((record) => record.id == analysisId)) return;
    await _save([for (final record in state) record.id == analysisId ? record.published(collectibleId) : record]);
  }

  Future<void> remove(String id) async {
    final prefs = ref.read(sharedPreferencesProvider);
    final hidden = [id, ...?prefs.getStringList(_hiddenKey)?.where((h) => h != id)].take(_hiddenLimit).toList();
    await prefs.setStringList(_hiddenKey, hidden);
    await _save(state.where((record) => record.id != id).toList());
  }

  Future<void> clear() async {
    await ref.read(sharedPreferencesProvider).setString(_clearedAtKey, DateTime.now().toUtc().toIso8601String());
    await _save(const []);
  }

  /// Adds analyses the server remembers but this phone does not (another
  /// phone, a reinstall). Entries removed or cleared here stay away.
  Future<void> syncFromServer() async {
    final page = await ref.read(recognitionRepositoryProvider).history(size: limit);
    final prefs = ref.read(sharedPreferencesProvider);
    final hidden = prefs.getStringList(_hiddenKey)?.toSet() ?? const <String>{};
    final clearedAt = DateTime.tryParse(prefs.getString(_clearedAtKey) ?? '');
    final known = {for (final record in state) record.id};
    final additions = [
      for (final item in page.items)
        if (!known.contains(item.analysisId) &&
            !hidden.contains(item.analysisId) &&
            (clearedAt == null || (item.analyzedAt?.isAfter(clearedAt) ?? false)))
          ScanRecord.fromHistoryItem(item),
    ];
    if (additions.isEmpty) return;
    final merged = [...state, ...additions]..sort((a, b) => b.at.compareTo(a.at));
    await _save(merged.take(limit).toList());
  }

  Future<void> _save(List<ScanRecord> records) async {
    state = records;
    await ref.read(sharedPreferencesProvider).setString(_key, jsonEncode([for (final r in records) r.toJson()]));
  }
}

/// Small JPEG of the photo as a data URI, made on a background isolate.
Future<String> makeThumbnail(String path, {int quarterTurns = 0, int size = 160}) async {
  final source = await readLocalBytes(path);
  return compute((Uint8List source) {
  var image = img.decodeImage(source);
  if (image == null) throw const FormatException('unreadable image');
  image = img.bakeOrientation(image);
  final turns = quarterTurns % 4;
  if (turns != 0) image = img.copyRotate(image, angle: 90 * turns);
  final square = img.copyResizeCropSquare(image, size: size);
  return 'data:image/jpeg;base64,${base64Encode(img.encodeJpg(square, quality: 72))}';
  }, source);
}
