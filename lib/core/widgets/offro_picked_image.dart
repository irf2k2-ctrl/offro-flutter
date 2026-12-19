// lib/core/widgets/offro_picked_image.dart
//
// Shows an image value the way the app stores it: a `data:image/...;base64,` URI (older records / legacy fallback),
// an https URL (Cloudinary or the new R2 domain) or a server-relative path. Used by the upload screens' previews and avatars.
import 'dart:convert';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../utils/image_url.dart';

/// Decoded bytes of a base64 data URI, or null when [value] is not a decodable data URI.
Uint8List? dataUriBytes(String? value) {
  final v = (value ?? '').trim();
  if (!v.startsWith('data:image')) return null;
  try {
    return base64Decode(v.split(',').last);
  } catch (_) {
    return null;
  }
}

/// ImageProvider for avatars / DecorationImage; null when there is nothing displayable.
ImageProvider? offroImageProvider(String? value) {
  final bytes = dataUriBytes(value);
  if (bytes != null) return MemoryImage(bytes);
  final url = resolveImageUrl(value);
  if (url.startsWith('http://') || url.startsWith('https://')) return CachedNetworkImageProvider(url);
  return null;
}

/// Widget for previews. [placeholder] is shown when the value is empty / undecodable.
Widget offroImage(String? value, {double? width, double? height, BoxFit fit = BoxFit.cover, Widget? placeholder}) {
  final bytes = dataUriBytes(value);
  if (bytes != null) return Image.memory(bytes, width: width, height: height, fit: fit, gaplessPlayback: true);
  final url = resolveImageUrl(value);
  if (url.startsWith('http://') || url.startsWith('https://')) {
    return CachedNetworkImage(
      imageUrl: url, width: width, height: height, fit: fit,
      errorWidget: (_, __, ___) => placeholder ?? const SizedBox.shrink(),
    );
  }
  return placeholder ?? const SizedBox.shrink();
}
