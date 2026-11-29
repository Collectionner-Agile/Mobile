import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/media/image_pipeline.dart';

/// Lets the person take or choose a profile picture and returns it ready to upload, or null when
/// they close the picker. It is small on purpose: the server may keep it inside the profile itself,
/// which travels with every sign-in. A provider, so tests can stand in for the camera.
final avatarPhotoProvider = Provider<Future<Uint8List?> Function(ImageSource source)>(
  (ref) => (source) async {
    final picked = await ImageSourcePicker().pick(source);
    return picked == null ? null : prepareJpeg(picked.path, maxDimension: 512);
  },
);
