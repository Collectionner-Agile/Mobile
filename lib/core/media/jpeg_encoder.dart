import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;

import '../../app/config/app_config.dart';

/// Photo preparation that works on bytes alone, so it also builds for the web.
class ImageProcessingException implements Exception {
  const ImageProcessingException(this.reason);
  final ImageProcessingFailure reason;
}

enum ImageProcessingFailure { unreadable, tooLarge }

/// Decodes, fixes EXIF orientation, applies a manual rotation, downsizes and
/// re-encodes as JPEG. Re-encoding also strips EXIF metadata such as GPS location.
/// It takes a moment: call it off the UI thread.
Uint8List encodeUploadJpeg(
  Uint8List source, {
  int quarterTurns = 0,
  int maxDimension = 1600,
  int maxBytes = AppConfig.maxUploadBytes,
}) {
  img.Image? image;
  try {
    image = img.decodeImage(source);
  } catch (_) {
    // Some decoders throw on bytes that are not a picture instead of returning null.
    image = null;
  }
  if (image == null) throw const ImageProcessingException(ImageProcessingFailure.unreadable);
  image = img.bakeOrientation(image);
  final turns = quarterTurns % 4;
  if (turns != 0) image = img.copyRotate(image, angle: 90 * turns);

  for (final (dimension, quality) in [(maxDimension, 85), (1280, 75), (1024, 68)]) {
    final longest = image.width > image.height ? image.width : image.height;
    final resized = longest > dimension
        ? img.copyResize(
            image,
            width: image.width >= image.height ? dimension : null,
            height: image.height > image.width ? dimension : null,
            interpolation: img.Interpolation.average,
          )
        : image;
    final bytes = img.encodeJpg(resized, quality: quality);
    if (bytes.length <= maxBytes) return bytes;
  }
  throw const ImageProcessingException(ImageProcessingFailure.tooLarge);
}

/// [encodeUploadJpeg] on a background isolate (on the web it runs in place).
Future<Uint8List> prepareJpegBytes(Uint8List source, {int maxBytes = AppConfig.maxUploadBytes}) =>
    compute(_encode, (source, maxBytes));

Uint8List _encode((Uint8List, int) request) => encodeUploadJpeg(request.$1, maxBytes: request.$2);
