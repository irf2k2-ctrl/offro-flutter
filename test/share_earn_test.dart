// OffrO Share & Earn - Flutter tests: model parsing, referral link / install-referrer parsing, activity merge, share-string rules and
// source-level guarantees that Home, the Reward Points card, QR redemption and balance logic are untouched.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:offro_user/core/services/referral_capture.dart';
import 'package:offro_user/core/services/share_earn_service.dart';
import 'package:offro_user/core/services/voucher_filter.dart';
import 'package:offro_user/screens/share_earn/share_earn_strings.dart';

String src(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  group('ShareEarnInfo.fromJson', () {
    test('reads the backend view (no title or description is used)', () {
      final i = ShareEarnInfo.fromJson({
        'enabled': true, 'title': 'ignored', 'description': 'ignored', 'share_text': 'hi\nhttps://x/open?ref=ABCD2345',
        'points': 50, 'max_referrals': 3, 'shared': 4, 'registered': 2, 'limit_reached': false, 'referral_code': 'ABCD2345',
        'image_path': '/share-earn/image/IN?v=1', 'recent': [{'points': 50, 'date': '2026-12-01T10:00:00Z', 'note': 'x'}],
      });
      expect(i.enabled, isTrue);
      expect((i.points, i.maxReferrals, i.shared, i.registered), (50, 3, 4, 2));
      expect(i.shareText, endsWith('https://x/open?ref=ABCD2345'));
      expect(i.shareText.contains('Referral code'), isFalse);
      expect(i.imageUrl('https://api'), 'https://api/share-earn/image/IN?v=1');
    });
    test('a disabled or malformed response is safe', () {
      expect(ShareEarnInfo.fromJson({'enabled': false, 'country': 'IN'}).enabled, isFalse);
      final i = ShareEarnInfo.fromJson({'enabled': true, 'points': 'x', 'recent': 'nope'});
      expect(i.points, 0);
      expect(i.recent, isEmpty);
      expect(i.imageUrl('https://api'), '');
    });
  });

  group('activity data', () {
    test('parses own counts and credits only', () {
      final a = ShareEarnActivityData.fromJson({
        'enabled': true, 'shared': 3, 'registered': 1, 'max_referrals': 5, 'points_earned': 50, 'limit_reached': false,
        'credits': [{'points': 50, 'date': '2026-12-01T10:00:00Z'}],
      });
      expect((a.shared, a.registered, a.pointsEarned, a.credits.length), (3, 1, 50, 1));
      expect(ShareEarnActivityData.fromJson({}).credits, isEmpty);
    });
  });

  const stg = 'offro-backend-staging-d375.up.railway.app';

  group('referral URL validation (security)', () {
    ReferralLink? p(String u, {String staging = stg}) => parseReferralUri(Uri.parse(u), stagingHost: staging);

    test('valid production link (theoffro.com/open)', () {
      final l = p('https://theoffro.com/open?ref=abcd2345&t=1765000000', staging: '');
      expect((l?.code, l?.openedAtSeconds), ('ABCD2345', 1765000000));
      expect(p('https://THEOFFRO.com/open?ref=ABCD2345', staging: '')?.code, 'ABCD2345'); // host case never matters
    });
    test('valid staging join link only for the exact configured staging host', () {
      expect(p('https://$stg/share-earn/join?ref=ABCD2345')?.code, 'ABCD2345');
      expect(p('https://other-staging-x.up.railway.app/share-earn/join?ref=ABCD2345'), isNull); // another staging host
      expect(p('https://$stg/share-earn/join?ref=ABCD2345', staging: ''), isNull);           // production build: no staging host at all
      expect(p('https://$stg/open?ref=ABCD2345'), isNull);                                   // /open is production-only
    });
    test('production host cannot use the staging path and staging host cannot use /open', () {
      expect(p('https://theoffro.com/share-earn/join?ref=ABCD2345'), isNull);
    });
    test('the offro:// scheme link', () {
      expect(p('offro://share-earn/join?ref=ABCD2345&t=1765000001')?.openedAtSeconds, 1765000001);
      expect(p('offro://share-earn/other?ref=ABCD2345'), isNull);
      expect(p('offro://elsewhere/join?ref=ABCD2345'), isNull);
      expect(p('offro://user@share-earn/join?ref=ABCD2345'), isNull);
    });
    test('unrelated domains', () {
      for (final u in [
        'https://example.com/open?ref=ABCD2345',
        'https://evil.example/share-earn/join?ref=ABCD2345',
        'https://google.com/open?ref=ABCD2345',
      ]) {
        expect(p(u), isNull, reason: u);
      }
    });
    test('lookalike domains', () {
      for (final u in [
        'https://theoffro.com.evil.com/open?ref=ABCD2345',
        'https://evil-theoffro.com/open?ref=ABCD2345',
        'https://theoffro.co/open?ref=ABCD2345',
        'https://theoffro.com@evil.com/open?ref=ABCD2345',
        'https://www.theoffro.com/open?ref=ABCD2345', // not in the App Links configuration
        'https://app.theoffro.com/open?ref=ABCD2345',
        'https://offro-backend-staging-d375.up.railway.app.evil.com/share-earn/join?ref=ABCD2345',
        'https://x$stg/share-earn/join?ref=ABCD2345',
      ]) {
        expect(p(u), isNull, reason: u);
      }
    });
    test('unexpected schemes, ports, credentials and paths', () {
      for (final u in [
        'http://theoffro.com/open?ref=ABCD2345',
        'ftp://theoffro.com/open?ref=ABCD2345',
        'javascript:alert(1)',
        'intent://theoffro.com/open?ref=ABCD2345',
        'https://theoffro.com:8443/open?ref=ABCD2345',
        'https://user:pw@theoffro.com/open?ref=ABCD2345',
        'https://theoffro.com/open/?ref=ABCD2345',
        'https://theoffro.com/Open?ref=ABCD2345',
        'https://theoffro.com/open/extra?ref=ABCD2345',
      ]) {
        expect(p(u), isNull, reason: u);
      }
    });
    test('malformed links and null', () {
      expect(parseReferralUri(null), isNull);
      expect(p('not a url'), isNull);
      expect(p(''), isNull);
      expect(p('https://'), isNull);
      expect(p('https://theoffro.com'), isNull);
      expect(p('https://theoffro.com/open'), isNull);
    });
    test('invalid codes', () {
      for (final c in ['', 'abc', 'AB', 'ABCDEFGHIJKLM', '<script>', 'AB CD', 'ABCD-23\u00e945', 'ABC%00DEF', '../../x']) {
        expect(p('https://theoffro.com/open?ref=${Uri.encodeQueryComponent(c)}', staging: ''), isNull, reason: c);
      }
      expect(p('https://theoffro.com/open?ref=ab-cd%202345', staging: '')?.code, 'ABCD2345'); // separators are tolerated, then validated
    });
    test('staging host helper', () {
      expect(referralStagingHostFor('https://$stg'), stg);
      expect(referralStagingHostFor('https://api.theoffro.com'), '');
      expect(referralStagingHostFor('not a url'), '');
      expect(referralStagingHostFor(''), '');
      expect(isStagingHost('theoffro.com'), isFalse);
      expect(isStagingHost('staging.example.com'), isTrue);
    });
  });

  group('automatic referral capture (other)', () {
    test('Play install referrer value', () {
      final l = parseInstallReferrer('ref=ABCD2345&t=1765000000');
      expect((l?.code, l?.openedAtSeconds), ('ABCD2345', 1765000000));
      expect(parseInstallReferrer('utm_source=google-play&utm_medium=organic'), isNull);
      expect(parseInstallReferrer(''), isNull);
      expect(parseInstallReferrer(null), isNull);
    });
    test('share ids are unique and long enough for the backend', () {
      final ids = {for (int i = 0; i < 50; i++) ShareEarnService.newShareId()};
      expect(ids.length, 50);
      expect(ids.every((s) => s.length >= 8), isTrue);
    });
  });

  group('voucher filtering', () {
    test('only fulfilled (allocated) vouchers are shown; pending, rejected and malformed rows are not', () {
      final out = allocatedVouchersOnly([
        {'status': 'pending', 'voucher_value': 20},
        {'status': 'fulfilled', 'voucher_value': 20, 'voucher_code': 'AMZ-1'},
        {'status': 'rejected'},
        {'voucher_value': 5},
        'junk',
        null,
      ]);
      expect(out.length, 1);
      expect((out.single as Map)['voucher_code'], 'AMZ-1');
    });
    test('no allocated vouchers gives an empty list (the screen then shows the empty state)', () {
      expect(allocatedVouchersOnly([]), isEmpty);
      expect(allocatedVouchersOnly([{'status': 'pending'}]), isEmpty);
    });
    test('the Rewards tab uses the filter, has an empty state, no placeholder and no Processing card', () {
      final w = src('lib/screens/wallet/wallet_page.dart');
      expect(w, contains('allocatedVouchersOnly(v)'));
      expect(w, contains('ShareEarnStrings.vouchersEmptyTitle'));
      expect(w.contains('voucherProcessing'), isFalse);
      expect(w.contains('_voucherCard('), isFalse);
    });
  });

  group('wording', () {
    test('the reward line uses the configured points, never a hardcoded value', () {
      expect(ShareEarnStrings.earnLine(1), 'Earn 1 point for every successful referral.');
      expect(ShareEarnStrings.earnLine(50), 'Earn 50 points for every successful referral.');
      expect(ShareEarnStrings.heading, 'Share & Earn');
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
    });
    test('no credits returns the same list', () {
      final scans = [{'store_name': 'Cafe', 'date': 'x', 'points': 1}];
      expect(identical(mergeShareEarnActivity(scans, const []), scans), isTrue);
    });
  });

  group('source guarantees', () {
    test('Home is exactly as before: no Share & Earn UI in the Home screen code', () {
      final m = src('lib/main.dart');
      expect(m.contains('HomeRewardsPager'), isFalse);
      expect(m.contains('RewardsCardPager'), isFalse);
      expect(m, contains('child: _HomeRewardsCard('));
      expect(m, contains('WalletPage(token: widget.token)'));
    });
    test('Profile > My activity has Share & Earn right after Notifications and opens its own screen', () {
      final m = src('lib/main.dart');
      final n = m.indexOf('label: context.l10n.profileNotifications');
      final s = m.indexOf('label: ShareEarnStrings.heading');
      expect(n, greaterThan(0));
      expect(s, greaterThan(n));
      expect(m, contains('ShareEarnActivityScreen(token: widget.token)'));
    });
    test('the Rewards tab pager wraps the balance card; both cards get the same height', () {
      final w = src('lib/screens/wallet/wallet_page.dart');
      expect(w, contains('RewardsCardPager(token: widget.token, rewardsCard: _balanceCard(total))'));
      final s = src('lib/screens/share_earn/share_earn_screens.dart');
      expect(s, contains('if (info == null || !info.enabled) return widget.rewardsCard;'));
      expect(s, contains('maintainSize: true'));
      expect(s, contains('Positioned.fill('));
      expect(s, contains('BorderRadius.circular(OffroRadii.hero)'));
      expect(s, contains('EdgeInsets.fromLTRB(OffroSpacing.gutter, 24, OffroSpacing.gutter, 0)'));
      expect(s, contains('color: OffroColors.beige')); // a different solid brand colour from the dark-green balance card
    });
    test('vouchers: no placeholder card, empty state, only the customer\'s own vouchers; How rewards work is a sheet', () {
      final w = src('lib/screens/wallet/wallet_page.dart');
      expect(w.contains('_voucherCard('), isFalse);
      expect(w, contains('_vouchersSection(),'));
      expect(w, contains('ShareEarnStrings.vouchersEmptyTitle'));
      expect(w, contains('Api.walletVouchers(widget.token)'));
      expect(w, contains('showModalBottomSheet('));
      expect(w.contains('                _howItWorks(),\n'), isFalse); // no longer a separate section
      expect(w, contains('Api.withdraw(widget.token, _redeemAt)')); // Redeem unchanged
    });
    test('WhatsApp button: #25D366, white official icon, share image + clickable link', () {
      final s = src('lib/screens/share_earn/share_earn_screens.dart');
      expect(s, contains('Color(0xFF25D366)'));
      expect(s, contains("Image.asset('assets/whatsapp_white.png'"));
      expect(s, contains('ShareEarnShare.share(ctx, i)'));
      final h = src('lib/core/widgets/share_earn_share.dart');
      expect(h, contains('Share.shareXFiles('));
      expect(h, contains('i.shareText'));
      expect(File('assets/whatsapp_white.png').existsSync(), isTrue);
    });
    test('details open in place (bottom sheet): no separate Share & Earn screen or route', () {
      final s = src('lib/screens/share_earn/share_earn_screens.dart');
      expect(s.contains('class ShareEarnScreen'), isFalse);
      expect(s.contains('Navigator.push'), isFalse);
      expect(s.contains('appRoute('), isFalse);
      expect(s, contains('showModalBottomSheet('));
      expect(s, contains('onOpen: () => _openSheet(ShareEarnSection.all)'));
      expect(s, contains('onHow: () => _openSheet(ShareEarnSection.how)'));
      expect(s, contains('onTerms: () => _openSheet(ShareEarnSection.terms)'));
      expect(s, contains('Color(0x8CB8D9C3)')); // same check-circle colour as "How rewards work"
    });
    test('carousel: second card peeks in, swipe + dots, same height via the hidden balance card', () {
      final s = src('lib/screens/share_earn/share_earn_screens.dart');
      expect(s, contains('viewportFraction: _fraction'));
      expect(s, contains('padEnds: false'));
      expect(s, contains('for (int i = 0; i < 2; i++)'));
      expect(s, contains('widget.rewardsCard'));
    });
    test('card layout: image contained above the curve, stats on their own line, whole block scales instead of clipping', () {
      final s = src('lib/screens/share_earn/share_earn_screens.dart');
      expect(s, contains('fit: BoxFit.contain'));
      expect(s.contains('BoxFit.cover'), isFalse);
      expect(s, contains('FittedBox('));
      expect(s, contains('BoxFit.scaleDown'));
      expect(s, contains("'\${ShareEarnStrings.shared} \${info.shared}  |  \${ShareEarnStrings.registered} \${info.registered}'"));
      expect(s, contains('WhatsAppButton('));
      expect(s.contains('ShareEarnStrings.cardAction'), isFalse); // the old green "Share & earn" pill is gone
    });
    test('sharing: original campaign image only, no referral code, native WhatsApp with share-sheet fallback', () {
      final h = src('lib/core/widgets/share_earn_share.dart');
      expect(h.contains('referralCode'), isFalse);
      expect(h.contains('shareImageCode'), isFalse);
      expect(h, contains('_downloadOriginal('));
      expect(h, contains('sniffImageType('));
      expect(h, contains("MethodChannel('com.offro.app/whatsapp_share')"));
      expect(h, contains('Share.shareXFiles('));
      final k = src('android/app/src/main/kotlin/com/offro/app/MainActivity.kt');
      expect(k, contains('com.offro.app/whatsapp_share'));
      expect(k, contains('"com.whatsapp"'));
      expect(src('android/app/src/main/res/xml/file_paths.xml'), contains('cache-path'));
    });
    test('sniffImageType reads the real format from the bytes', () {
      expect(sniffImageType([0x89, 0x50, 0x4E, 0x47, 0, 0])?.ext, 'png');
      expect(sniffImageType([0xFF, 0xD8, 0xFF, 0xE0])?.mime, 'image/jpeg');
      expect(sniffImageType([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50])?.ext, 'webp');
      expect(sniffImageType([0x47, 0x49, 0x46, 0x38, 0x39])?.ext, 'gif');
      expect(sniffImageType('<html>'.codeUnits), isNull);
      expect(sniffImageType(const []), isNull);
    });
    test('no manual referral-code entry anywhere; registration sends only the captured claim', () {
      final l = src('lib/screens/auth/login_screen.dart');
      expect(l.contains('_refC'), isFalse);
      expect(l, contains('ReferralCapture.pendingClaimId()'));
      final a = src('lib/core/services/api_service.dart');
      expect(a, contains('"referral_claim_id": referralClaimId'));
      expect(a.contains('"referral_code": referralCode'), isFalse);
    });
    test('title and description are not shown to customers', () {
      final s = src('lib/screens/share_earn/share_earn_screens.dart');
      expect(s.contains('info.title'), isFalse);
      expect(s.contains('.description'), isFalse);
      expect(s, contains('ShareEarnStrings.earnLine(info.points)'));
    });
    test('Android/iOS link configuration: verified production App Link untouched, additive offro:// scheme', () {
      final m = src('android/app/src/main/AndroidManifest.xml');
      expect(m, contains('android:scheme="https" android:host="theoffro.com" android:path="/open"'));
      expect(m, contains('android:scheme="offro" android:host="share-earn"'));
      expect(src('ios/Runner/Runner.entitlements'), contains('applinks:theoffro.com'));
      expect(src('ios/Runner/RunnerRelease.entitlements'), contains('applinks:theoffro.com'));
      expect(src('ios/Runner/Info.plist'), contains('<string>offro</string>'));
    });
    test('QR redemption, reward credit and balance calls are not used by Share & Earn', () {
      for (final f in [
        'lib/core/services/share_earn_service.dart',
        'lib/core/services/referral_capture.dart',
        'lib/screens/share_earn/share_earn_screens.dart',
        'lib/core/widgets/share_earn_share.dart',
      ]) {
        final s = src(f);
        expect(s.contains('redeemQR'), isFalse, reason: f);
        expect(s.contains('/user/redeem'), isFalse, reason: f);
        expect(s.contains('withdraw'), isFalse, reason: f);
      }
      expect(src('lib/core/services/api_service.dart'), contains('_get("/user/redemptions", token: token)'));
    });
  });
}
