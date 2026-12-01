import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/media/image_pipeline.dart';
import '../../../core/media/jpeg_encoder.dart';

/// Five photos travel in one request, so each is kept well under the single-photo limit: together
/// they stay below the 10 MB a server accepts per request by default.
const conditionPhotoMaxBytes = 1500 * 1024;

/// Lets the person take or choose one photo for the condition score and returns it ready to
/// upload, or null when they close the picker. A provider, so tests can stand in for the camera.
final conditionPhotoProvider = Provider<Future<Uint8List?> Function(ImageSource source)>(
  (ref) => (source) async {
    final picked = await ImageSourcePicker().pick(source);
    if (picked == null) return null;
    return prepareJpegBytes(await XFile(picked.path).readAsBytes(), maxBytes: conditionPhotoMaxBytes);
  },
);
