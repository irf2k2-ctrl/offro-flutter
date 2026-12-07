import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:offro_user/core/autopay/autopay_diag.dart';

const _authorised = {'available': true, 'diag': {'authorised': true, 'mode': 'TEST', 'environment': 'staging'}};

AutopayDiag _on([Map<String, dynamic> el = _authorised]) {
  final d = AutopayDiag.forTest();
  d.now = () => DateTime.utc(2026, 12, 6, 18, 0);
  d.configureFromEligibility(el);
  d.startAttempt();
  return d;
}

void main() {
  group('off by default / authorisation comes from the backend', () {
    test('nothing is recorded and no headers are sent for ordinary customers', () {
      final d = AutopayDiag.forTest();
      d.record('x', ok: true);
      d.onBackend('subscribe', 502, {'diag': {'code': 'a'}});
      d.onNetwork('subscribe', Exception('boom'));
      expect(d.enabled, isFalse);
      expect(d.events, isEmpty);
      expect(d.headers, isEmpty);
    });
    test('an eligibility answer without diag keeps it off, and switches it off again', () {
      final d = _on();
      expect(d.enabled, isTrue);
      d.configureFromEligibility({'available': true});
      expect(d.enabled, isFalse);
      expect(d.events, isEmpty);
    });
    test('mode and environment are whatever the backend says (one APK for Test and Live)', () {
      final d = AutopayDiag.forTest();
      d.configureFromEligibility({'diag': {'authorised': true, 'mode': 'TEST', 'environment': 'staging'}});
      expect(d.mode, 'TEST');
      d.configureFromEligibility({'diag': {'authorised': true, 'mode': 'live', 'environment': 'staging'}});
      expect(d.mode, 'LIVE');
      d.configureFromEligibility({'diag': {'authorised': true, 'mode': 'whatever'}});
      expect(d.mode, 'UNKNOWN');
    });
    test('the correlation id is sent in the headers and changes per attempt', () {
      final d = _on();
      final first = d.headers['X-Correlation-Id'];
      expect(d.headers['X-Autopay-Diag'], '1');
      expect(RegExp(r'^ap-[0-9a-f]{16}$').hasMatch(first!), isTrue);
      d.startAttempt();
      expect(d.headers['X-Correlation-Id'], isNot(first));
    });
  });

  group('backend responses become stages', () {
    test('plan creation failure', () {
      final d = _on();
      d.onBackend('subscribe', 502, {'detail': 'Could not start AutoPay right now.', 'diag': {'stage': 'subscribe_plan', 'code': 'razorpay_capability_denied',
        'outcome': 'failed', 'mode': 'LIVE', 'corr': 'c1', 'razorpay_http': 400, 'razorpay_description': 'Subscriptions is not enabled on this account'}});
      final plan = d.events.firstWhere((e) => e.stage == 'plan_creation');
      expect(plan.ok, isFalse);
      expect(plan.code, 'razorpay_capability_denied');
      expect(d.events.any((e) => e.stage == 'subscription_creation'), isFalse);
      expect(d.mode, 'LIVE'); // taken from the backend answer
    });
    test('subscription creation failure after a good plan', () {
      final d = _on();
      d.onBackend('subscribe', 502, {'diag': {'stage': 'subscribe_subscription', 'code': 'razorpay_id_not_found', 'outcome': 'failed', 'plan_source': 'cached',
        'razorpay_description': 'The id provided does not exist', 'hint': 'cached plan id was rejected'}});
      expect(d.events.firstWhere((e) => e.stage == 'plan_creation').ok, isTrue);
      final sub = d.events.firstWhere((e) => e.stage == 'subscription_creation');
      expect(sub.ok, isFalse);
      expect(sub.code, 'razorpay_id_not_found');
      expect(d.events.first.extra['hint'], contains('cached plan'));
    });
    test('success of both creations', () {
      final d = _on();
      d.onBackend('subscribe', 200, {'diag': {'stage': 'subscribe_subscription', 'code': 'ok', 'outcome': 'ok', 'plan_source': 'created'}});
      expect(d.events.where((e) => e.ok == true).map((e) => e.stage), containsAll(['subscribe.backend_response', 'plan_creation', 'subscription_creation']));
    });
    test('an undecided answer (202 / outcome unknown) is UNKNOWN, never success or failure', () {
      final d = _on();
      d.onBackend('verify', 202, {'confirmed': false, 'diag': {'code': 'payment_id_absent_not_recorded_yet', 'outcome': 'unknown'}});
      expect(d.events.first.ok, isNull);
      expect(d.events.first.result, 'UNKNOWN');
      d.onBackend('subscribe', 502, {'diag': {'stage': 'subscribe_subscription', 'code': 'read_timeout', 'outcome': 'unknown'}});
      expect(d.events.firstWhere((e) => e.stage == 'subscription_creation').ok, isNull);
    });
    test('a server-recorded first payment is shown as webhook / reconcile evidence', () {
      final d = _on();
      d.onBackend('verify', 200, {'confirmed': true, 'diag': {'code': 'payment_id_absent_recorded_by_server', 'outcome': 'ok', 'paid_via': 'webhook'}});
      expect(d.events.last.stage, 'webhook_or_reconcile');
      expect(d.events.last.code, 'recorded_via_webhook');
    });
    test('network errors: TLS is a failure, a timeout is UNKNOWN', () {
      final d = _on();
      d.onNetwork('subscribe', Exception('HandshakeException: certificate verify failed'));
      d.onNetwork('subscribe', Exception('TimeoutException after 0:00:20'));
      expect(d.events[0].code, 'tls_certificate_error');
      expect(d.events[0].ok, isFalse);
      expect(d.events[1].code, 'client_timeout');
      expect(d.events[1].ok, isNull);
    });
    test('a checkout success callback is recorded as UNKNOWN (not proof) and missing ids are shown as ABSENT', () {
      final d = _on();
      d.record('checkout_callback', ok: null, code: 'success_callback', extra: {'payment_id': 'ABSENT', 'subscription_id': maskId('sub_ABCDEF123456')});
      final e = d.events.single;
      expect(e.result, 'UNKNOWN');
      expect(e.extra['payment_id'], 'ABSENT');
      expect(e.extra['subscription_id'], 'sub_...3456');
    });
  });

  group('attempts and the cached-plan check', () {
    final attempts = [
      {'target': 'dns', 'ok': false, 'http': 400, 'code': 'razorpay_id_not_found', 'ms': 700},
      {'target': 'ip1', 'ok': false, 'http': null, 'code': 'network_unreachable', 'ms': 7000},
      {'target': 'ip2', 'ok': false, 'code': 'network_unreachable'},
    ];
    test('every attempt is listed separately and in order', () {
      expect(formatAttempts(attempts), 'dns:HTTP 400 razorpay_id_not_found (700ms) | ip1:network_unreachable (7000ms) | ip2:network_unreachable');
      expect(formatAttempts(null), '');
      expect(formatAttempts([{'target': 'dns', 'ok': true, 'http': 200}]), 'dns:OK 200');
    });
    test('the first Razorpay answer and the attempts reach the stage list and the report', () {
      final d = _on();
      d.onBackend('subscribe', 502, {'diag': {'stage': 'subscribe_subscription', 'code': 'razorpay_id_not_found', 'outcome': 'failed', 'razorpay_http': 400,
        'razorpay_description': 'The id provided does not exist', 'final_attempt_code': 'network_unreachable', 'attempts': attempts}});
      final e = d.events.first;
      expect(e.code, 'razorpay_id_not_found');
      expect(e.extra['attempts'], contains('dns:HTTP 400'));
      expect(e.extra['final_attempt_code'], 'network_unreachable');
      expect(d.buildReport(), contains('razorpay_description=The id provided does not exist'));
    });
    test('the plan check appears in the report with masked ids', () {
      final d = _on();
      final r = d.buildReport(server: {'plan_check': [{'plan_id': 'plan_...4ag1', 'verdict': 'not_found_in_current_mode', 'cached_mode': 'unrecorded', 'current_key_mode': 'LIVE',
        'razorpay_http': 400, 'razorpay_description': 'The id provided does not exist', 'attempts': attempts}]});
      expect(r, contains('verdict=not_found_in_current_mode'));
      expect(r, contains('current_key_mode=LIVE'));
      expect(r, contains('plan_...4ag1'));
    });
    test('the screen only reads: it never calls anything that creates a payment or subscription', () {
      final src = File('lib/screens/merchant/autopay_diagnostic_screen.dart').readAsStringSync();
      expect(src.contains('planCheck: planCheck'), isTrue);
      expect(RegExp(r'autopaySubscribe|autopayVerify|autopayCancel|initiateSubscription').hasMatch(src), isFalse);
    });
  });

  group('sanitisation', () {
    test('ids are masked', () {
      expect(maskId('pay_ABCDEF123456'), 'pay_...3456');
      expect(maskId(''), isNull);
    });
    test('keys, signatures, phones, e-mails, bearer tokens and full ids never survive', () {
      final out = sanitizeDiagText('k rzp_live_AbCdEf123 sig ${'ab12' * 16} ph +91 98765 43210 m a.b@c.com pay_ABCDEFGH123456 Bearer abcdef123456789 ${'x' * 400}');
      for (final bad in ['rzp_live_AbCdEf', 'ab12ab12', '98765 43210', 'a.b@c.com', 'ABCDEFGH123456', 'abcdef123456789']) {
        expect(out.contains(bad), isFalse, reason: bad);
      }
      expect(out.length, lessThanOrEqualTo(200));
    });
    test('the shareable report contains no secrets or personal data and shows masked ids, mode and correlation id', () {
      final d = _on();
      d.record('checkout_callback', ok: false, code: 'error_callback_2', message: 'failed for 9876543210 key rzp_test_SECRETKEY1 pay_ABCDEFGH123456 sig ${'f' * 64}');
      d.onBackend('subscribe', 502, {'diag': {'stage': 'subscribe_plan', 'code': 'razorpay_bad_request', 'outcome': 'failed', 'razorpay_description': 'bad 9876543210 a@b.co'}});
      final r = d.buildReport(server: {'eligibility': {'available': true}, 'keys_configured': true, 'webhook_secret_configured': true,
        'mandate': {'status': 'created', 'subscription_id': 'sub_...1234', 'paid_count': 0, 'activated': false}, 'probe': {'ok': false, 'code': 'razorpay_auth_failed', 'razorpay_http': 401}});
      for (final bad in ['9876543210', 'rzp_test_SECRETKEY1', 'ABCDEFGH123456', 'f' * 64, 'a@b.co']) {
        expect(r.contains(bad), isFalse, reason: bad);
      }
      expect(r, contains('Razorpay mode (reported by backend): TEST'));
      expect(r, contains('corr=${d.corr}'));
      expect(r, contains('NOT proof of payment'));
      expect(r, contains('FAILURE'));
      expect(r, contains('razorpay_auth_failed'));
    });
    test('the event list is bounded', () {
      final d = _on();
      for (var i = 0; i < AutopayDiag.maxEvents + 50; i++) {
        d.record('s$i', ok: true);
      }
      expect(d.events.length, AutopayDiag.maxEvents);
    });
  });

  group('wiring (source checks - Flutter is not runnable in the sandbox)', () {
    final screens = File('lib/screens/merchant/merchant_screens.dart').readAsStringSync();
    final api = File('lib/core/services/api_service.dart').readAsStringSync();
    test('the diagnostic entry exists only when the backend enabled diagnostics', () {
      expect(screens.contains('if (AutopayDiag.I.enabled)'), isTrue);
      expect(screens.contains("AutopayDiag.I.configureFromEligibility(el)"), isTrue);
    });
    test('the mode is never hardcoded in the diagnostic code', () {
      final src = File('lib/core/autopay/autopay_diag.dart').readAsStringSync() + File('lib/screens/merchant/autopay_diagnostic_screen.dart').readAsStringSync();
      expect(RegExp(r"mode\s*=\s*'(TEST|LIVE)'").hasMatch(src), isFalse);
      expect(src.contains('rzp_'), isTrue); // only inside the sanitiser patterns
      expect(RegExp(r'kRazorpayKey').hasMatch(src), isFalse);
    });
    test('only the AutoPay API calls use the diagnostic hooks; Pay Once calls are untouched', () {
      expect(RegExp('AutopayDiag').allMatches(api).length, greaterThanOrEqualTo(6));
      final i = api.indexOf('static Future<Map<String,dynamic>> initiateSubscription');
      expect(i, greaterThan(0));
      expect(api.substring(i, i + 300).contains('AutopayDiag'), isFalse);
    });
    test('every other Dart file stays free of the diagnostics', () {
      const allowed = ['autopay_diag.dart', 'autopay_diagnostic_screen.dart', 'api_service.dart', 'merchant_screens.dart'];
      final offenders = Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')).where((f) => !allowed.contains(f.uri.pathSegments.last)).where((f) => f.readAsStringSync().contains('AutopayDiag')).map((f) => f.path).toList();
      expect(offenders, isEmpty);
    });
  });
}
