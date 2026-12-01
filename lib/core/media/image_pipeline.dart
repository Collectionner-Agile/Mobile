import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';

import '../../app/config/app_config.dart';
import '../../app/theme/tokens.dart';
import 'jpeg_encoder.dart';
import 'local_file.dart';

export 'jpeg_encoder.dart' show ImageProcessingException, ImageProcessingFailure;

/// [encodeUploadJpeg] for a photo on disk, on a background isolate so the UI keeps 60 fps.
Future<Uint8List> prepareJpeg(
  String path, {
  int quarterTurns = 0,
  int maxDimension = 1600,
  int maxBytes = AppConfig.maxUploadBytes,
}) async {
  final source = await readLocalBytes(path);
  // compute() uses a background isolate on a device and runs in place on the web.
  return compute(_encodeFile, (source, quarterTurns, maxDimension, maxBytes));
}

Uint8List _encodeFile((Uint8List, int, int, int) request) =>
    encodeUploadJpeg(request.$1, quarterTurns: request.$2, maxDimension: request.$3, maxBytes: request.$4);

class PickedImage {
  const PickedImage(this.path);
  final String path;
}

enum PickFailure { permissionDenied, cancelled }

class PickException implements Exception {
  const PickException(this.reason);
  final PickFailure reason;
}

class ImageSourcePicker {
  ImageSourcePicker([ImagePicker? picker]) : _picker = picker ?? ImagePicker();
  final ImagePicker _picker;

  /// Requests only the permission the chosen source needs, at the moment of use.
  Future<PickedImage?> pick(ImageSource source) async {
    try {
      final file = await _picker.pickImage(
        source: source,
        // Asking for a max size makes iOS hand back JPEG instead of HEIC.
        maxWidth: 2400,
        maxHeight: 2400,
        imageQuality: 92,
        requestFullMetadata: false,
      );
      return file == null ? null : PickedImage(file.path);
    } on Exception catch (error) {
      final text = error.toString().toLowerCase();
      if (text.contains('denied') || text.contains('permission')) {
        throw const PickException(PickFailure.permissionDenied);
      }
      rethrow;
    }
  }

  Future<List<PickedImage>> pickMany({int limit = 5}) async {
    final files = await _picker.pickMultiImage(
      maxWidth: 2400,
      maxHeight: 2400,
      imageQuality: 92,
      limit: limit,
      requestFullMetadata: false,
    );
    return files.map((file) => PickedImage(file.path)).toList(growable: false);
  }
}

Future<String?> cropImage(BuildContext context, String path, {required String title}) async {
  final brand = context.brand;
  final cropped = await ImageCropper().cropImage(
    sourcePath: path,
    compressFormat: ImageCompressFormat.jpg,
    compressQuality: 95,
    uiSettings: [
      AndroidUiSettings(
        toolbarTitle: title,
        toolbarColor: BrandColors.light.ink,
        toolbarWidgetColor: Colors.white,
        statusBarLight: false,
        activeControlsWidgetColor: brand.accent,
        backgroundColor: Colors.black,
        initAspectRatio: CropAspectRatioPreset.original,
        lockAspectRatio: false,
        hideBottomControls: false,
      ),
      IOSUiSettings(title: title, aspectRatioLockEnabled: false),
      if (kIsWeb) WebUiSettings(context: context),
    ],
  );
  return cropped?.path;
}
