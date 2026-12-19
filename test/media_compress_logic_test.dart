// Pure-Dart tests of the image preparation logic (no plugin, no device). Run: flutter test test/media_compress_logic_test.dart
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:offro_user/core/media/image_compress_logic.dart';

/// Fake encoder: output size = baseSize * quality / 100 for WebP, 1.4x for JPEG. Can be told to fail.
class FakeEncoder implements ImageEncoder {
  FakeEncoder({this.baseSize = 400000, this.webpFails = false, this.jpegFails = false, this.thumbFails = false});
  final int baseSize;
  final bool webpFails, jpegFails, thumbFails;
  final List<String> calls = [];

  @override
  Future<Uint8List?> encodeFile(String path, {required String format, required int quality}) async {
    calls.add('$format@$quality');
    if (format == kWebp && webpFails) return null;
    if (format == kJpeg && jpegFails) throw Exception('jpeg boom');
    final n = (baseSize * quality / 100 * (format == kJpeg ? 1.4 : 1)).round();
    return Uint8List(n);
  }

  @override
  Future<Uint8List?> encodeThumbnail(Uint8List bytes, {required String format, required int quality}) async {
    if (thumbFails) return null;
    return Uint8List((8000 * quality / 50).round()); // 11.5 KB at q72
  }
}

void main() {
  group('targets per image kind', () {
    test('sizes match the backend purposes and the agreed limits', () {
      expect(ImageKind.profile.maxPx, 512);
      expect(ImageKind.profile.targetBytes, 100 * 1024);
      expect(ImageKind.logo.maxPx, 512);
      expect(ImageKind.product.maxPx, 800);
      expect(ImageKind.product.targetBytes, 150 * 1024);
      expect(ImageKind.deal.maxPx, 800);
      expect(ImageKind.banner.maxPx, 1080);
      expect(ImageKind.banner.targetBytes, 400 * 1024);
      expect(ImageKind.store.maxPx, 1080);
      expect(ImageKind.category.maxPx, 512);
    });

    test('purpose strings are exactly what /media/upload/authorize accepts for app accounts', () {
      const accountPurposes = {'profile', 'logo', 'store', 'product', 'deal', 'banner', 'influencer'};
      for (final k in [ImageKind.profile, ImageKind.logo, ImageKind.store, ImageKind.product, ImageKind.deal, ImageKind.banner, ImageKind.influencer]) {
        expect(accountPurposes.contains(k.purpose), isTrue, reason: k.name);
      }
    });
  });

  group('WebP compression', () {
    test('outputs WebP and keeps the highest quality that fits the target', () async {
      final enc = FakeEncoder(baseSize: 400000); // q=90 -> 360 KB; fits banner (400 KB) at once
      final out = await compressForUpload(enc, '/tmp/x.jpg', ImageKind.banner);
      expect(out.contentType, kWebp);
      expect(out.quality, 90);
      expect(out.size, lessThanOrEqualTo(ImageKind.banner.targetBytes));
      expect(enc.calls, ['image/webp@90']); // stopped at the first fit
    });

    test('adaptive quality: steps down until under target, not further', () async {
      final enc = FakeEncoder(baseSize: 300000); // 100 KB target (profile): q90=270K, q82=246K ... q28 would fit; ladder floor is 42
      final out = await compressForUpload(enc, '/tmp/x.jpg', ImageKind.profile);
      expect(out.contentType, kWebp);
      // no quality on the ladder fits 100 KB -> smallest result (lowest quality) is used, upload is NOT refused
      expect(out.quality, kQualityLadder.last);
      expect(out.size, (300000 * kQualityLadder.last / 100).round());
    });

    test('stops at the first quality that fits (mid ladder)', () async {
      final enc = FakeEncoder(baseSize: 180000); // 150 KB target (product): q82=147.6K fits, q90=162K does not
      final out = await compressForUpload(enc, '/tmp/x.jpg', ImageKind.product);
      expect(out.quality, 82);
      expect(out.size, lessThanOrEqualTo(150 * 1024));
    });

    test('thumbnail is produced from the compressed bytes and is small', () async {
      final out = await compressForUpload(FakeEncoder(), '/tmp/x.jpg', ImageKind.deal);
      expect(out.thumbSize, greaterThan(0));
      expect(out.thumbSize, lessThanOrEqualTo(kThumbMaxBytes));
      expect(out.thumbSize, lessThan(out.size));
    });
  });

  group('fallbacks', () {
    test('JPEG is used only when WebP genuinely fails (and is flagged as image/jpeg)', () async {
      final enc = FakeEncoder(webpFails: true);
      final out = await compressForUpload(enc, '/tmp/x.jpg', ImageKind.deal);
      expect(out.contentType, kJpeg);
      expect(enc.calls.where((c) => c.startsWith('image/webp')).length, kQualityLadder.length); // every WebP quality tried first
      expect(enc.calls.any((c) => c.startsWith('image/jpeg')), isTrue);
    });

    test('the original file is NEVER the fallback: if no encoder works we throw', () async {
      final enc = FakeEncoder(webpFails: true, jpegFails: true);
      expect(() => compressForUpload(enc, '/tmp/x.jpg', ImageKind.deal), throwsA(isA<ImageCompressException>()));
    });

    test('a thumbnail failure is an error, not a silent skip', () async {
      expect(() => compressForUpload(FakeEncoder(thumbFails: true), '/tmp/x.jpg', ImageKind.deal), throwsA(isA<ImageCompressException>()));
    });
  });

  group('resize contract (long edge <= max, aspect kept, never upscaled)', () {
    test('landscape', () {
      final r = fitWithin(4000, 3000, 800);
      expect(r.width, 800);
      expect(r.height, 600);
    });
    test('portrait', () {
      final r = fitWithin(3000, 4000, 800);
      expect(r.width, 600);
      expect(r.height, 800);
    });
    test('square', () {
      final r = fitWithin(2000, 2000, 512);
      expect(r.width, 512);
      expect(r.height, 512);
    });
    test('small images are not upscaled', () {
      final r = fitWithin(300, 200, 800);
      expect(r.width, 300);
      expect(r.height, 200);
    });
    test('extreme panorama keeps at least 1 px', () {
      final r = fitWithin(10000, 10, 1080);
      expect(r.width, 1080);
      expect(r.height, greaterThanOrEqualTo(1));
    });
    test('aspect ratio preserved within rounding', () {
      final r = fitWithin(4032, 3024, 1080);
      expect((r.width / r.height - 4032 / 3024).abs(), lessThan(0.01));
    });
  });
}
