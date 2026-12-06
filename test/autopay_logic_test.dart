import 'package:flutter_test/flutter_test.dart';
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
}
