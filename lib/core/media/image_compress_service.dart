// lib/core/media/image_compress_service.dart
//
// Plugin-backed [ImageEncoder] (flutter_image_compress). WebP on Android and iOS; metadata (EXIF/GPS) is dropped.
// Resizing is NOT done here: the image picker already limits the long edge (maxWidth = maxHeight = ImageKind.maxPx) while keeping
// the aspect ratio, never upscaling, and without decoding the full camera frame in Dart. minWidth/minHeight are set high so the
// plugin never rescales a second time.
import 'dart:typed_data';

import 'package:flutter_image_compress/flutter_image_compress.dart';

import 'image_compress_logic.dart';

class PluginImageEncoder implements ImageEncoder {
  const PluginImageEncoder();

  CompressFormat _fmt(String format) => format == kWebp ? CompressFormat.webp : CompressFormat.jpeg;

  @override
  Future<Uint8List?> encodeFile(String path, {required String format, required int quality}) =>
      FlutterImageCompress.compressWithFile(path, minWidth: 4096, minHeight: 4096, quality: quality, format: _fmt(format), keepExif: false);

  @override
  Future<Uint8List?> encodeThumbnail(Uint8List bytes, {required String format, required int quality}) =>
      FlutterImageCompress.compressWithList(bytes, minWidth: kThumbPx, minHeight: kThumbPx, quality: quality, format: _fmt(format), keepExif: false);
}
