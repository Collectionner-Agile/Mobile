import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:image_picker/image_picker.dart' show XFile;

Future<Uint8List> readLocalBytes(String path) => XFile(path).readAsBytes();

/// A browser address does not outlive the page, so a photo kept from an earlier visit is gone.
bool localFileExists(String path) => false;

Widget localImage(
  String path, {
  double? width,
  double? height,
  BoxFit? fit,
  int? cacheWidth,
  String? semanticLabel,
  ImageErrorWidgetBuilder? errorBuilder,
}) => Image.network(
  path,
  width: width,
  height: height,
  fit: fit,
  semanticLabel: semanticLabel,
  errorBuilder: errorBuilder,
);
