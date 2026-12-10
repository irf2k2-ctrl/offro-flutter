import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:offro_user/core/pricing/country_money.dart' show ApiException;
import 'package:offro_user/core/autopay/autopay_logic.dart';

void main() {
  group('offer rules', () {
    test('offered only when the server allows it and no discount code is applied', () {
      expect(autopayOffered(serverAvailable: true, discountApplied: false), isTrue);
      expect(autopayOffered(serverAvailable: false, discountApplied: false), isFalse); // non-India / not configured
      expect(autopayOffered(serverAvailable: true, discountApplied: true), isFalse);   // discount codes stay Pay Once
    });
    test('Pay Once is the default and a discount code always wins', () {
      expect(autopayEffective(userChoice: false, serverAvailable: true, discountApplied: false), isFalse);
      expect(autopayEffective(userChoice: true, serverAvailable: true, discountApplied: false), isTrue);
      expect(autopayEffective(userChoice: true, serverAvailable: true, discountApplied: true), isFalse);
      expect(autopayEffective(userChoice: true, serverAvailable: false, discountApplied: false), isFalse);
    });
  });

  group('checkout options', () {
    final order = {'razorpay_key': 'rzp_test_x', 'razorpay_subscription_id': 'sub_1', 'plan_label': '3 Months', 'merchant_phone': '999'};
    test('uses subscription_id and never order_id or amount', () {
      final o = autopayCheckoutOptions(order, logoUrl: 'https://x/logo.png')!;
      expect(o['subscription_id'], 'sub_1');
      expect(o.containsKey('order_id'), isFalse);
      expect(o.containsKey('amount'), isFalse);
      expect(o['key'], 'rzp_test_x');
    });
    test('returns null without a key or subscription id', () {
      expect(autopayCheckoutOptions({'razorpay_subscription_id': 'sub_1'}, logoUrl: ''), isNull);
      expect(autopayCheckoutOptions({'razorpay_key': 'k'}, logoUrl: ''), isNull);
    });
  });

  group('request bodies', () {
    test('subscribe is always a Store subscription and carries no discount code', () {
      final b = autopaySubscribeBody(storeId: 's1', plan: '3months', fromDate: '2026-12-10');
      expect(b['kind'], 'store_subscription');
      expect(b['store_id'], 's1');
      expect(b['plan'], '3months');
      expect(b.containsKey('discount_code'), isFalse);
      expect(kAutopayKind, 'store_subscription');
    });
    test('verify sends the payment id only; the signature is optional and the subscription id is never sent', () {
      final none = autopayVerifyBody(storeId: 's1', paymentId: 'pay_1');
      expect(none.keys.toSet(), {'store_id', 'razorpay_payment_id'});
      expect(autopayVerifyBody(storeId: 's1', paymentId: 'pay_1', signature: '').containsKey('razorpay_signature'), isFalse);
      expect(autopayVerifyBody(storeId: 's1', paymentId: 'pay_1', signature: 'abc')['razorpay_signature'], 'abc');
      expect(none.containsKey('razorpay_subscription_id'), isFalse);
    });
  });

  group('retry policy', () {
    test('a definite refusal is never retried', () {
      expect(autopayShouldRetry(const ApiException('x', code: 'autopay_not_verified', status: 400)), isFalse);
      expect(autopayShouldRetry(Exception('This payment has already been used.')), isFalse);
      expect(autopayShouldRetry(Exception('Too many attempts. Please wait a few minutes and try again.')), isFalse);
    });
    test('network trouble, server errors and "not confirmed yet" are retried', () {
      expect(autopayShouldRetry(const AutopayPending('p')), isTrue);
      expect(autopayShouldRetry(const ApiException('x', status: 502)), isTrue);
      expect(autopayShouldRetry(Exception('SocketException: Failed host lookup')), isTrue);
      expect(autopayShouldRetry(Exception('Invalid server response (HTTP 502)')), isTrue);
      expect(autopayShouldRetry(Exception('Error 503')), isTrue);
    });
  });

  group('verification', () {
    test('only an explicit confirmed:true counts as paid', () {
      expect(autopayVerifyConfirmed({'confirmed': true}), isTrue);
      expect(autopayVerifyConfirmed({'confirmed': false}), isFalse);
      expect(autopayVerifyConfirmed({'message': 'ok'}), isFalse);
      expect(autopayVerifyConfirmed(null), isFalse);
    });
  });

  group('status', () {
    test('parses a live mandate with a failure notice', () {
      final s = AutopayStatus.fromResponse({'autopay': {'status': 'pending', 'plan': '1month', 'amount': 588.82,
        'notice': {'kind': 'payment_failed', 'message': 'failed'}}})!;
      expect(s.isLive, isTrue);
      expect(s.canCancel, isTrue);
      expect(s.hasProblem, isTrue);
      expect(s.noticeMessage, 'failed');
    });
    test('a cancelled mandate is not live; no mandate gives null', () {
      expect(AutopayStatus.fromResponse({'autopay': {'status': 'cancelled'}})!.isLive, isFalse);
      expect(AutopayStatus.fromResponse({'autopay': null}), isNull);
      expect(AutopayStatus.fromResponse(null), isNull);
    });
    test('activated reflects the server having recorded the first payment', () {
      expect(AutopayStatus.fromResponse({'autopay': {'status': 'authenticated', 'activated': true}})!.activated, isTrue);
      expect(AutopayStatus.fromResponse({'autopay': {'status': 'created'}})!.activated, isFalse);
    });
    test('active is healthy', () {
      expect(AutopayStatus.fromResponse({'autopay': {'status': 'active'}})!.hasProblem, isFalse);
    });
  });

  group('strings', () {
    test('English and Arabic cover every status', () {
      for (final lang in ['en', 'ar']) {
        final t = AutopayStrings.forLanguage(lang);
        for (final st in ['active', 'authenticated', 'pending', 'halted', 'cancelled', 'completed', 'created']) {
          expect(t.statusLabel(st), isNotEmpty);
        }
        expect(t.title, isNotEmpty);
        expect(t.discountNote, isNotEmpty);
      }
      expect(AutopayStrings.forLanguage('ar').title, isNot(AutopayStrings.forLanguage('en').title));
    });
  });

  group('scope: Store subscriptions only', () {
    // AutoPay may be used by the Store subscription screen and nothing else (no banner, product, booking, daily service, meal plan).
    List<File> dartFiles() => Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')).toList();

    test('no other Dart file references the AutoPay API or logic', () {
      const allowed = ['autopay_logic.dart', 'autopay_panel.dart', 'api_service.dart', 'merchant_screens.dart'];
      final offenders = <String>[];
      for (final f in dartFiles()) {
        final name = f.uri.pathSegments.last;
        if (allowed.contains(name)) continue;
        var src = f.readAsStringSync();
        // Pay by Points (Store subscriptions) is a separate payment option on the same screen. Its files may MENTION AutoPay in comments
        // (it explains that the two are mutually exclusive) but their CODE must never reference AutoPay: no API, no logic, no mandate.
        if (f.path.replaceAll('\\', '/').contains('lib/core/pay_by_points/')) src = src.replaceAll(RegExp(r'//.*'), '');
        if (RegExp('autopay', caseSensitive: false).hasMatch(src)) offenders.add(f.path);
      }
      expect(offenders, isEmpty);
    });

    test('Pay by Points code never calls or imports anything AutoPay', () {
      final dir = Directory('lib/core/pay_by_points');
      final files = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.dart')).toList();
      expect(files, isNotEmpty);
      for (final f in files) {
        final code = f.readAsStringSync().replaceAll(RegExp(r'//.*'), '');
        expect(RegExp('autopay|mandate|razorpay', caseSensitive: false).hasMatch(code), isFalse, reason: f.path);
      }
      // its API method is its own endpoint and sits apart from the AutoPay ones
      final api = File('lib/core/services/api_service.dart').readAsStringSync();
      final m = RegExp(r'subscribeWithPoints\([^;]*;').firstMatch(api);
      expect(m, isNotNull);
      expect(m!.group(0)!.contains('/merchant/subscribe/points'), isTrue);
      expect(m.group(0)!.toLowerCase().contains('autopay'), isFalse);
    });

    test('inside merchant_screens.dart only the SubscribePage (store subscription) uses AutoPay', () {
      final src = File('lib/screens/merchant/merchant_screens.dart').readAsStringSync();
      final start = src.indexOf('class SubscribePage');
      final end = src.indexOf('// ─────────── Merchant Invoices Page');
      expect(start, greaterThan(0));
      expect(end, greaterThan(start));
      final outside = src.substring(0, start) + src.substring(end);
      expect(RegExp('autopay', caseSensitive: false).hasMatch(outside.replaceAll("import '../../core/autopay/autopay_logic.dart';", '').replaceAll("import '../../core/autopay/autopay_panel.dart';", '')), isFalse);
    });

    test('the shared Payment Successful screen and the panel know nothing about stores, bookings or meal plans', () {
      final screen = File('lib/screens/payment/payment_success_screen.dart').readAsStringSync();
      expect(RegExp('autopay', caseSensitive: false).hasMatch(screen), isFalse); // generic optional slot only
      final panel = File('lib/core/autopay/autopay_panel.dart').readAsStringSync();
      expect(RegExp('subscribe|booking|appointment|meal', caseSensitive: false).hasMatch(panel), isFalse);
    });

    test('the Pay Once API calls are untouched', () {
      final api = File('lib/core/services/api_service.dart').readAsStringSync();
      expect(api.contains('"/merchant/subscribe/verify"'), isTrue);
      expect(api.contains('"/merchant/subscribe"'), isTrue);
    });
  });
  group('production cleanup: no diagnostic or test-only AutoPay code remains', () {
    test('the diagnostic recorder, screen and API method are gone, the real flow is intact', () {
      expect(File('lib/core/autopay/autopay_diag.dart').existsSync(), isFalse);
      expect(File('lib/screens/merchant/autopay_diagnostic_screen.dart').existsSync(), isFalse);
      final api = File('lib/core/services/api_service.dart').readAsStringSync();
      final ms = File('lib/screens/merchant/merchant_screens.dart').readAsStringSync();
      for (final w in ['AutopayDiag', 'autopayDiagnostic', 'X-Autopay-Diag', 'autopay_diag']) {
        expect(api.contains(w), isFalse, reason: w);
        expect(ms.contains(w), isFalse, reason: w);
      }
      expect(api.contains('/merchant/autopay/subscribe'), isTrue);
      expect(api.contains('/merchant/autopay/verify'), isTrue);
      expect(api.contains('/merchant/autopay/cancel'), isTrue);
      expect(ms.contains('AutopayCheckoutController'), isTrue);
    });
  });
}
