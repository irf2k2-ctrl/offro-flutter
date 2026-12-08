// OffrO Share & Earn (Phase 1) - Flutter tests: model parsing, referral-code handling, activity merge, and source-level guarantees that
// the existing Rewards card, QR redemption and registration behaviour are untouched.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:offro_user/core/services/share_earn_service.dart';

String src(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  group('ShareEarnInfo.fromJson', () {
    test('reads the backend view', () {
      final i = ShareEarnInfo.fromJson({
        'enabled': true, 'title': 'Share', 'share_text': 'hi https://x/open?ref=ABCD2345', 'points': 50, 'max_referrals': 3,
        'shared': 4, 'registered': 2, 'limit_reached': false, 'referral_code': 'ABCD2345', 'image_path': '/share-earn/image/IN?v=1',
        'recent': [{'points': 50, 'date': '2026-12-01T10:00:00Z', 'note': 'x'}],
      });
      expect(i.enabled, isTrue);
      expect((i.points, i.maxReferrals, i.shared, i.registered), (50, 3, 4, 2));
      expect(i.recent.single.points, 50);
      expect(i.imageUrl('https://api'), 'https://api/share-earn/image/IN?v=1');
    });
    test('a disabled or malformed response is safe', () {
      expect(ShareEarnInfo.fromJson({'enabled': false, 'country': 'IN'}).enabled, isFalse);
      final i = ShareEarnInfo.fromJson({'enabled': true, 'points': 'x', 'recent': 'nope'});
      expect(i.points, 0);
      expect(i.recent, isEmpty);
      expect(i.imageUrl('https://api'), '');
    });
    test('limit reached keeps the card data and flags it', () {
      final i = ShareEarnInfo.fromJson({'enabled': true, 'limit_reached': true, 'registered': 3, 'max_referrals': 3});
      expect(i.enabled && i.limitReached, isTrue);
    });
  });

  group('referral code handling', () {
    test('clean + looksLikeCode', () {
      expect(ShareEarnService.clean(' ab-cd 2345 '), 'ABCD2345');
      expect(ShareEarnService.looksLikeCode('ABCD2345'), isTrue);
      expect(ShareEarnService.looksLikeCode('abc'), isFalse);
      expect(ShareEarnService.looksLikeCode('<script>'), isFalse);
      expect(ShareEarnService.looksLikeCode(''), isFalse);
    });
    test('share ids are unique and long enough for the backend', () {
      final ids = {for (int i = 0; i < 50; i++) ShareEarnService.newShareId()};
      expect(ids.length, 50);
      expect(ids.every((s) => s.length >= 8), isTrue);
    });
  });

  group('activity merge (additive)', () {
    test('adds Share & Earn credits newest-first without touching scan rows', () {
      final scans = [
        {'store_name': 'Cafe', 'date': '2026-12-05T10:00:00Z', 'points': 5},
        {'store_name': 'Shop', 'date': '2026-11-01T10:00:00Z', 'points': 3},
      ];
      final out = mergeShareEarnActivity(scans, const [ShareEarnActivity(50, '2026-12-03T10:00:00Z')], title: 'Share & Earn reward');
      expect(out.map((r) => (r as Map)['store_name']).toList(), ['Cafe', 'Share & Earn reward', 'Shop']);
      expect(scans.length, 2);
      expect((out[1] as Map)['points'], 50);
    });
    test('no credits returns the same list', () {
      final scans = [{'store_name': 'Cafe', 'date': 'x', 'points': 1}];
      expect(identical(mergeShareEarnActivity(scans, const []), scans), isTrue);
    });
  });

  group('existing behaviour is untouched (source checks)', () {
    test('the Rewards card widget class is unchanged and still wired to the wallet', () {
      final m = src('lib/main.dart');
      expect(m, contains('class _HomeRewardsCard extends StatelessWidget'));
      expect(m, contains('rewardsCard: _HomeRewardsCard('));
      expect(m, contains('WalletPage(token: widget.token)'));
    });
    test('the pager shows only the original card unless the backend enables the campaign', () {
      final s = src('lib/screens/share_earn/share_earn_screens.dart');
      expect(s, contains('if (info == null || !info.enabled) return widget.rewardsCard;'));
      expect(s, contains('widget.isGuest'));
    });
    test('the reward credit, QR redemption and balance calls are not used by Share & Earn', () {
      for (final f in ['lib/core/services/share_earn_service.dart', 'lib/screens/share_earn/share_earn_screens.dart']) {
        final s = src(f);
        expect(s.contains('redeemQR'), isFalse, reason: f);
        expect(s.contains('/user/redeem'), isFalse, reason: f);
        expect(s.contains('withdraw'), isFalse, reason: f);
      }
    });
    test('registration only adds an optional referral_code and the share is counted after the share sheet is not dismissed', () {
      final a = src('lib/core/services/api_service.dart');
      expect(a, contains('"referral_code": referralCode'));
      expect(a, contains('"/user/share-earn/share"'));
      final s = src('lib/screens/share_earn/share_earn_screens.dart');
      expect(s, contains('ShareResultStatus.dismissed'));
      expect(s, contains('onPressed: (_busy || i.limitReached) ? null : _share'));
    });
    test('redemption history endpoint is still the one the wallet reads', () {
      expect(src('lib/core/services/api_service.dart'), contains('_get("/user/redemptions", token: token)'));
    });
  });
}
