// lib/core/media/image_compress_logic.dart
//
// Pure-Dart (no plugins, no dart:io) logic of the image preparation step, so it can be unit-tested without a device.
// The plugin-backed encoder lives in image_compress_service.dart.
//
// Rules (requirement text, summarised):
//  * output is WebP; JPEG only when WebP encoding genuinely fails (the backend accepts image/jpeg too);
//  * the ORIGINAL image is never uploaded as a fallback: if neither encoder works we throw;
//  * quality is adaptive: the highest quality that fits the target size is used; if even the lowest quality is
//    over target we still use that smallest result (we never degrade further than the floor, never fail on size alone);
//  * resizing (long edge <= maxPx, aspect ratio kept, never upscaled) is done BEFORE encoding by the image picker
//    (maxWidth = maxHeight = maxPx), which also keeps camera-sized images out of memory.
import 'dart:typed_data';

/// What kind of picture is being uploaded. [purpose] is the exact string the backend (`/media/upload/authorize`) expects.
enum ImageKind {
  profile('profile', 512, 100 * 1024),
  logo('logo', 512, 100 * 1024),
  influencer('influencer', 512, 100 * 1024),
  category('category', 512, 100 * 1024),
  product('product', 800, 150 * 1024),
  deal('deal', 800, 150 * 1024),
  store('store', 1080, 400 * 1024),
  banner('banner', 1080, 400 * 1024);

  const ImageKind(this.purpose, this.maxPx, this.targetBytes);
  final String purpose;
  final int maxPx;
  final int targetBytes;
}

const String kWebp = 'image/webp';
const String kJpeg = 'image/jpeg';

/// Qualities tried from best to smallest. The first result that fits the target is kept.
const List<int> kQualityLadder = [90, 82, 74, 66, 58, 50, 42];
const List<int> kThumbQualityLadder = [72, 58, 44];
const int kThumbMaxBytes = 30 * 1024; // backend hard limit for a thumbnail is 150 KB
const int kThumbPx = 300;

/// Encoder abstraction (real one: flutter_image_compress; tests: fakes). Return null / throw when encoding fails.
abstract class ImageEncoder {
  /// Encode the picked file at [path] in [format] (kWebp or kJpeg) at [quality] (1-100). EXIF/metadata must be dropped.
  Future<Uint8List?> encodeFile(String path, {required String format, required int quality});

  /// Encode a small thumbnail (long edge about [kThumbPx]) from already compressed [bytes].
  Future<Uint8List?> encodeThumbnail(Uint8List bytes, {required String format, required int quality});
}

class ImageCompressException implements Exception {
  ImageCompressException(this.message);
  final String message;
  @override
  String toString() => 'ImageCompressException: $message';
}

/// The final, upload-ready image (+ its thumbnail). [contentType] applies to both.
class CompressedImage {
  const CompressedImage({required this.bytes, required this.thumbBytes, required this.contentType, required this.quality});
  final Uint8List bytes;
  final Uint8List thumbBytes;
  final String contentType;
  final int quality;
  int get size => bytes.length;
  int get thumbSize => thumbBytes.length;
}

Future<({Uint8List bytes, int quality})?> _ladder(
  Future<Uint8List?> Function(int quality) encode,
  List<int> qualities,
  int targetBytes,
) async {
  Uint8List? best;
  int bestQ = qualities.last;
  for (final q in qualities) {
    Uint8List? out;
    try {
      out = await encode(q);
    } catch (_) {
      out = null;
    }
    if (out == null || out.isEmpty) continue;
    if (best == null || out.length < best.length) {
      best = out;
      bestQ = q;
    }
    if (out.length <= targetBytes) return (bytes: out, quality: q);
  }
  return best == null ? null : (bytes: best, quality: bestQ);
}

/// Compress [path] for [kind]. WebP first; JPEG only if WebP produced nothing at any quality.
Future<CompressedImage> compressForUpload(ImageEncoder encoder, String path, ImageKind kind) async {
  var format = kWebp;
  var main = await _ladder((q) => encoder.encodeFile(path, format: kWebp, quality: q), kQualityLadder, kind.targetBytes);
  if (main == null) {
    format = kJpeg; // WebP genuinely failed -> JPEG (supported by the backend). Never the original file.
    main = await _ladder((q) => encoder.encodeFile(path, format: kJpeg, quality: q), kQualityLadder, kind.targetBytes);
  }
  if (main == null) throw ImageCompressException('Could not encode the image');
  final thumb = await _ladder((q) => encoder.encodeThumbnail(main!.bytes, format: format, quality: q), kThumbQualityLadder, kThumbMaxBytes);
  if (thumb == null) throw ImageCompressException('Could not create the thumbnail');
  return CompressedImage(bytes: main.bytes, thumbBytes: thumb.bytes, contentType: format, quality: main.quality);
}

/// Size (w,h) an image must be shrunk to so that its long edge is <= [maxPx]. Aspect ratio kept, NEVER upscaled.
/// (The picker does this natively; the function documents/tests the contract and is used for sanity checks.)
({int width, int height}) fitWithin(int width, int height, int maxPx) {
  if (width <= 0 || height <= 0 || maxPx <= 0) return (width: width, height: height);
  final longEdge = width > height ? width : height;
  if (longEdge <= maxPx) return (width: width, height: height);
  final scale = maxPx / longEdge;
  int r(double v) => v.round() < 1 ? 1 : v.round();
  return (width: r(width * scale), height: r(height * scale));
}
