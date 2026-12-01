import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

Future<Uint8List> readLocalBytes(String path) => File(path).readAsBytes();

bool localFileExists(String path) => File(path).existsSync();

Widget localImage(
  String path, {
  double? width,
  double? height,
  BoxFit? fit,
  int? cacheWidth,
  String? semanticLabel,
  ImageErrorWidgetBuilder? errorBuilder,
}) => Image.file(
  File(path),
  width: width,
  height: height,
  fit: fit,
  cacheWidth: cacheWidth,
  semanticLabel: semanticLabel,
  errorBuilder: errorBuilder,
);
