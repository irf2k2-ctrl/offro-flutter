// Source-level guards for the screens that upload images, plus the display helper.
// Run: flutter test test/image_upload_screens_test.dart
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offro_user/core/widgets/offro_picked_image.dart';

const png1x1 = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

String read(String p) => File(p).readAsStringSync();

void main() {
  group('old base64 image upload is gone from every image screen', () {
    final screens = {
      'merchant': read('lib/screens/merchant/merchant_screens.dart'),
      'customer profile': read('lib/screens/home/profile_tab.dart'),
      'influencer': read('lib/screens/influencer/my_influencer_profile.dart'),
    };
    for (final e in screens.entries) {
      test('${e.key}: no base64 image encoding of picked images', () {
        expect(e.value.contains('data:image/jpeg;base64,\${base64Encode'), isFalse);
      });
    }
    test('merchant: video upload path is untouched (still base64 -> Cloudinary video endpoint)', () {
      expect(screens['merchant']!.contains('data:video/mp4;base64,\${base64Encode(bytes)}'), isTrue);
      expect(screens['merchant']!.contains('uploadBannerVideo'), isTrue);
    });
  });

  group('each screen uploads with the right purpose', () {
    final m = read('lib/screens/merchant/merchant_screens.dart');
    int count(String s, String needle) => needle.allMatches(s).length;
    test('merchant screens', () {
      expect(count(m, 'kind: ImageKind.banner'), 1);
      expect(count(m, 'kind: ImageKind.product'), 1);
      expect(count(m, 'kind: ImageKind.store'), 2); // main image + second image
      expect(count(m, 'kind: ImageKind.profile'), 2); // merchant profile + user header
      expect(count(m, 'kind: ImageKind.deal'), 1);
    });
    test('customer profile and influencer', () {
      expect(read('lib/screens/home/profile_tab.dart').contains('kind: ImageKind.profile'), isTrue);
      expect(read('lib/screens/influencer/my_influencer_profile.dart').contains('kind: ImageKind.influencer'), isTrue);
    });
    test('profile/record is updated with the confirmed value only (after the upload returns)', () {
      final p = read('lib/screens/home/profile_tab.dart');
      final upload = p.indexOf('pickAndUploadImage');
      final save = p.lastIndexOf('updateUserProfile');
      expect(upload, greaterThan(-1));
      expect(save, greaterThan(upload));
      expect(p.contains('if (picked == null'), isTrue);
    });
  });

  group('display helper (old and new image values)', () {
    test('base64 data URI is still readable', () {
      expect(dataUriBytes(png1x1), isNotNull);
      expect(offroImageProvider(png1x1), isA<MemoryImage>());
    });
    test('Cloudinary URL and new R2 URL both resolve to a network image', () {
      expect(offroImageProvider('https://res.cloudinary.com/demo/image/upload/v1/offro/stores/a.jpg'), isA<CachedNetworkImageProvider>());
      expect(offroImageProvider('https://images.theoffro.com/images/store/2026/12/${'a' * 32}.webp'), isA<CachedNetworkImageProvider>());
    });
    test('empty / junk values show nothing instead of crashing', () {
      expect(offroImageProvider(''), isNull);
      expect(offroImageProvider(null), isNull);
      expect(offroImageProvider('not an image'), isNull);
      expect(dataUriBytes('data:image/png;base64,@@@'), isNull);
    });
    testWidgets('offroImage renders a data URI as Image.memory and a missing value as the placeholder', (tester) async {
      await tester.pumpWidget(MaterialApp(home: Column(children: [
        offroImage(png1x1, width: 20, height: 20),
        offroImage('', placeholder: const Text('none')),
      ])));
      expect(find.byType(Image), findsOneWidget);
      expect(find.text('none'), findsOneWidget);
    });
  });
}
