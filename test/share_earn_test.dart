// OffrO Share & Earn - Flutter tests: model parsing, referral link / install-referrer parsing, activity merge, share-string rules and
// source-level guarantees that Home, the Reward Points card, QR redemption and balance logic are untouched.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:offro_user/core/services/referral_capture.dart';
import 'package:offro_user/core/services/share_earn_service.dart';
import 'package:offro_user/core/services/voucher_filter.dart';
import 'package:offro_user/l10n/gen/app_localizations_ar.dart';
import 'package:offro_user/l10n/gen/app_localizations_en.dart';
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
    test('short link https://<host>/r/CODE (production host, and exactly the configured staging host)', () {
      expect(p('https://theoffro.com/r/abcd2345', staging: '')?.code, 'ABCD2345');
      expect(p('https://$stg/r/ABCD2345')?.code, 'ABCD2345');
      expect(p('https://theoffro.com/r/ABCD2345?t=1765000000', staging: '')?.openedAtSeconds, 1765000000);
      for (final u in [
        'https://theoffro.com/r/', 'https://theoffro.com/r', 'https://theoffro.com/r/ABCD2345/x', 'https://theoffro.com/r/ab',
        'https://theoffro.com/R/ABCD2345', 'http://theoffro.com/r/ABCD2345', 'https://www.theoffro.com/r/ABCD2345',
        'https://theoffro.com.evil.com/r/ABCD2345', 'https://user@theoffro.com/r/ABCD2345', 'https://theoffro.com:8443/r/ABCD2345',
        'https://other-staging-x.up.railway.app/r/ABCD2345', 'https://example.com/r/ABCD2345',
      ]) {
        expect(p(u), isNull, reason: u);
      }
      expect(p('https://$stg/r/ABCD2345', staging: '')?.code, isNull); // production build never accepts a staging host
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
      expect(w, contains('context.l10n.walletVouchersEmptyTitle'));
      expect(w.contains('voucherProcessing'), isFalse);
      expect(w.contains('_voucherCard('), isFalse);
    });
  });

  group('wording', () {
    test('the reward line uses the configured points, never a hardcoded value', () {
      final en = AppLocalizationsEn();
      expect(en.shareEarnEarn(1), 'Earn 1 point for every successful referral.');
      expect(en.shareEarnEarn(50), 'Earn 50 points for every successful referral.');
      expect(en.shareEarnHeading, 'Share & Earn');
      expect(AppLocalizationsAr().shareEarnEarn(1), contains('1 نقطة'));
      expect(AppLocalizationsAr().shareEarnEarn(50), contains('50 نقاط'));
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

  group('translations (English + Arabic, RTL)', () {
    Map<String, dynamic> arb(String lang) => json.decode(File('lib/l10n/app_$lang.arb').readAsStringSync()) as Map<String, dynamic>;
    const keys = [
      'shareEarnHeading', 'shareEarnRewardPoints', 'shareEarnHowItWorks', 'shareEarnTermsLink', 'shareEarnTermsText',
      'shareEarnPointsPerReferral', 'shareEarnShared', 'shareEarnRegistered', 'shareEarnSuccessfulReferral', 'shareEarnPendingReferral',
      'shareEarnLimitReached', 'shareEarnWhatsApp', 'shareEarnShareMessage', 'shareEarnDownload', 'shareEarnStatusSuccess',
      'shareEarnStatusAlreadyRegistered', 'shareEarnStatusInvalid', 'shareEarnStatusFailed',
    ];
    test('every requested Share & Earn text has an English and an Arabic value (Arabic really is Arabic)', () {
      final en = arb('en'), ar = arb('ar');
      for (final k in keys) {
        expect((en[k] as String).trim(), isNotEmpty, reason: k);
        expect((ar[k] as String).trim(), isNotEmpty, reason: k);
        if (k != 'shareEarnDownload') expect(RegExp(r'[\u0600-\u06FF]').hasMatch(ar[k] as String), isTrue, reason: k);
      }
      Set<String> textKeys(Map<String, dynamic> m) => m.keys.where((k) => !k.startsWith('@')).toSet(); // '@key' metadata and '@@locale' headers are not texts
      expect(textKeys(ar), textKeys(en)); // both files have exactly the same keys
    });
    test('terms moved into the translation system word for word', () {
      final en = arb('en');
      expect(en['shareEarnTermsText'],
          '1. Rewards apply to eligible referrals only.\n2. Rewards are credited after successful registration and campaign requirements are met.\n3. Self-referrals, duplicate or fraudulent accounts are not eligible.\n4. OffrO may modify or end the programme at any time.');
      expect(AppLocalizationsEn().shareEarnTermsText, en['shareEarnTermsText']);
      expect(AppLocalizationsAr().shareEarnTermsText, arb('ar')['shareEarnTermsText']);
    });
    test('the generated code, remote-override layer and schema know the new keys (Arabic can be changed remotely)', () {
      for (final k in keys) {
        expect(src('lib/l10n/gen/app_localizations.dart'), contains(k), reason: k);
        expect(src('lib/core/l10n/remote/generated/app_localizations_ar_remote.dart'), contains("_overrides['$k']"), reason: k);
        expect(src('lib/core/l10n/remote/generated/remote_l10n_schema.dart'), contains("'$k'"), reason: k);
      }
    });
    test('no hard-coded English in the Share & Earn widgets; layout is direction-aware (RTL)', () {
      for (final f in ['lib/screens/share_earn/share_earn_screens.dart', 'lib/core/widgets/share_earn_share.dart']) {
        final s = src(f);
        expect(s.contains('ShareEarnStrings'), isFalse, reason: f);
        expect(RegExp(r"Text\(\s*'[A-Za-z]").hasMatch(s), isFalse, reason: f);
        expect(s.contains('TextAlign.left'), isFalse, reason: f);
        expect(s.contains('Alignment.centerLeft'), isFalse, reason: f);
        expect(s.contains('EdgeInsets.only(left'), isFalse, reason: f);
      }
      final c = src('lib/screens/share_earn/share_earn_screens.dart');
      expect(c, contains('AlignmentDirectional'));
      expect(c, contains('context.l10n'));
      // Direction-awareness without requiring a particular widget: nothing is pinned to a physical left/right edge with a one-sided
      // offset (only the symmetric left+right pair of the content area), and the content is laid out with Row / Column,
      // which follow the text direction.
      expect(RegExp(r'Positioned\(\s*left:\s*\d+,\s*top:').hasMatch(c), isFalse);
      expect(RegExp(r'Positioned\(\s*right:\s*\d+,\s*top:').hasMatch(c), isFalse);
      expect(c, contains('crossAxisAlignment: CrossAxisAlignment.start'));
      expect(c, contains('Row(crossAxisAlignment: CrossAxisAlignment.center'));
    });
    test('heading is in the beige content area under the image, never an overlay on the campaign image', () {
      final c = src('lib/screens/share_earn/share_earn_screens.dart');
      final card = c.substring(c.indexOf('class ShareEarnCard'), c.indexOf('class ShareEarnDetails'));
      final imageEnd = card.indexOf('_CurveGlossPainter(curveY)');
      final heading = card.indexOf("ValueKey('share_earn_heading')");
      final content = card.indexOf('top: curveY + 16');
      expect(imageEnd, greaterThan(0));
      expect(content, greaterThan(imageEnd));   // the content area starts below the curve
      expect(heading, greaterThan(content));    // and the heading is inside it
      // the only things positioned over the image part are the image itself and the curve gloss
      expect(RegExp(r'PositionedDirectional\(').hasMatch(card), isFalse);
      expect(card.substring(card.indexOf('Image.network'), content).contains('shareEarnHeading'), isFalse); // nothing between the image and the content area
    });
    test('caption: Arabic uses the translated message; both end with the short link; no referral code', () {
      final h = src('lib/core/widgets/share_earn_share.dart');
      expect(h, contains("lang == 'ar' ? l.shareEarnShareMessage : i.shareMessage"));
      expect(h, contains("[msg.trim(), link].join('\\n')")); // the source has the two characters \ and n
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
    test('Profile > Share & Earn (right after Notifications) opens the existing Rewards tab on the card, no separate screen', () {
      final m = src('lib/main.dart');
      final n = m.indexOf('label: context.l10n.profileNotifications');
      final s = m.indexOf('label: context.l10n.shareEarnHeading');
      expect(n, greaterThan(0));
      expect(s, greaterThan(n));
      expect(m.contains('ShareEarnActivityScreen('), isFalse);
      final tail = m.substring(s, s + 400);
      expect(tail, contains('ShareEarnFocus.request();'));
      expect(tail, contains('_onNavTap(3);'));
      final e = src('lib/screens/share_earn/share_earn_screens.dart');
      expect(e, contains('Scrollable.ensureVisible('));
      expect(e, contains('animateToPage(1'));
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
      expect(w, contains('context.l10n.walletVouchersEmptyTitle'));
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
      // Logo + share icon only (no long text); label is only the accessibility name / tooltip.
      expect(s, contains('Icons.share_rounded'));
      expect(s, contains('message: label'));
      // How it works / Terms show their complete label (wrapping, never ellipsised).
      expect(s, contains('softWrap: true'));
      final h = src('lib/core/widgets/share_earn_share.dart');
      expect(h, contains('Share.shareXFiles('));
      expect(h, contains('i.shareText'));
      expect(File('assets/whatsapp_white.png').existsSync(), isTrue);
    });
    test('card tap does nothing new; How it works / Terms keep their panels (bottom sheet), no new screen, route or popup on the card', () {
      final s = src('lib/screens/share_earn/share_earn_screens.dart');
      expect(s.contains('class ShareEarnScreen'), isFalse);
      expect(s.contains('Navigator.push'), isFalse);
      expect(s.contains('appRoute('), isFalse);
      expect(s.contains('onOpen'), isFalse);
      expect(s.contains('GestureDetector('), isFalse); // the card body has no tap handler at all
      expect(s, contains('onHow: () => _openSheet(ShareEarnSection.how)'));
      expect(s, contains('onTerms: () => _openSheet(ShareEarnSection.terms)'));
      expect(s, contains('showModalBottomSheet(')); // the existing panels, unchanged
      expect(s, contains('Color(0x8CB8D9C3)')); // same check-circle colour as "How rewards work"
    });
    test('carousel: second card peeks in, swipe + dots, same height via the hidden balance card', () {
      final s = src('lib/screens/share_earn/share_earn_screens.dart');
      expect(s, contains('viewportFraction: _fraction'));
      expect(s, contains('padEnds: false'));
      expect(s, contains('for (int i = 0; i < 2; i++)'));
      expect(s, contains('widget.rewardsCard'));
    });
    test('card layout: image fills the top edge to edge (cover), curve clip, badge, stats line, pills with (i) icon', () {
      final s = src('lib/screens/share_earn/share_earn_screens.dart');
      expect(s, contains('fit: BoxFit.cover'));
      expect(s, contains('child: ClipPath('));
      expect(s, contains('height: curveY + 20'));
      expect(s, contains('_AboveCurveClipper'));
      // The heading is in the beige content area under the image, never drawn over the campaign image.
      expect(s, contains("key: const ValueKey('share_earn_heading')"));
      expect(s, contains('l.shareEarnHeading.toUpperCase()'));
      expect(s.contains('PositionedDirectional(\n                  end: 14,'), isFalse);
      expect(s, contains("'\${l.shareEarnShared} \${info.shared}  |  \${l.shareEarnRegistered} \${info.registered}'"));
      expect(s, contains('Icons.info_outline_rounded'));
      expect(s, contains('class _InfoPill'));
      expect(s, contains('OffroRadii.pillRadius'));
      expect(s, contains('FittedBox('));
      expect(s, contains('BoxFit.scaleDown'));
      expect(s.contains('shareEarnCardAction'), isFalse);
    });
    test('no old-design flicker: unknown state reserves space, answer is cached per customer', () {
      final s = src('lib/screens/share_earn/share_earn_screens.dart');
      expect(s, contains('static final Map<String, ShareEarnInfo?> _cache'));
      expect(s, contains('if (!_resolved) {'));
      expect(s, contains('_giveUpTimer'));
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
      expect(s, contains('l.shareEarnEarn(info.points)'));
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
