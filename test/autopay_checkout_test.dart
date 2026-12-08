import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:offro_user/core/autopay/autopay_logic.dart';
import 'package:offro_user/core/pricing/country_money.dart' show ApiException;

/// Drives the checkout controller with a fake server and a fake clock: callback ORDER and DELAYED webhooks are fully deterministic.
class _H {
  int verifyCalls = 0, statusCalls = 0, successes = 0, pendings = 0, failures = 0;
  final List<String> events = [];
  final List<int> waited = [];
  bool activatedOnServer = false;
  int activateAfterStatusCalls = -1;                       // the "webhook" lands after this many status calls (-1 = never)
  Object? verifyThrows;
  Map? verifyReply;
  String invoice = 'INV-1';
  late AutopayCheckoutController c;

  _H() {
    c = AutopayCheckoutController(
      verify: (p, s) async {
        verifyCalls++;
        if (verifyThrows != null) throw verifyThrows!;
        return verifyReply;
      },
      status: () async {
        statusCalls++;
        if (activateAfterStatusCalls >= 0 && statusCalls > activateAfterStatusCalls) activatedOnServer = true;
        return AutopayStatus(status: activatedOnServer ? 'active' : 'created', activated: activatedOnServer, invoiceNo: activatedOnServer ? invoice : '');
      },
      onChecking: (a, {required blocking}) => events.add('checking:$a:${blocking ? 'dialog' : 'inline'}'),
      onSuccess: (i) { successes++; events.add('success:$i'); },
      onPending: () { pendings++; events.add('pending'); },
      onFailed: (e) { failures++; events.add('failed'); },
      delay: (d) async => waited.add(d.inSeconds),
    );
  }
}

void main() {
  group('defect 1 - a late error callback can never override a confirmed success', () {
    test('success first, error afterwards: one success, the error is ignored and nothing else is called', () async {
      final h = _H()..verifyReply = {'confirmed': true, 'invoice_no': 'INV-9'};
      expect(h.c.begin(), isTrue);
      await h.c.onSuccessCallback('pay_1', 'sig');
      expect(h.successes, 1);
      final calls = (h.verifyCalls, h.statusCalls);
      await h.c.onErrorCallback();
      await h.c.onErrorCallback(quick: true);
      expect(h.successes, 1);
      expect(h.failures + h.pendings, 0);
      expect((h.verifyCalls, h.statusCalls), calls);       // the late error does not even ask the server
      expect(h.c.isSettled, isTrue);
    });

    test('error confirmed by the server first, then a late success callback: still exactly one success screen', () async {
      final h = _H()..activatedOnServer = true;
      h.c.begin();
      await h.c.onErrorCallback();
      expect(h.successes, 1);
      h.verifyReply = {'confirmed': true, 'invoice_no': 'INV-9'};
      await h.c.onSuccessCallback('pay_1', 'sig');
      expect(h.successes, 1);
      expect(h.verifyCalls, 0);
    });

    test('a callback that arrives when no checkout is active is ignored', () async {
      final h = _H();
      await h.c.onErrorCallback();
      await h.c.onSuccessCallback('pay_1', 's');
      expect(h.events, isEmpty);
    });
  });

  group('defect 2 - success / error callback race', () {
    test('the confirming dialog is closed BEFORE the success screen is opened', () async {
      final h = _H()..verifyReply = {'confirmed': true, 'invoice_no': 'INV-1'};
      h.c.begin();
      await h.c.onSuccessCallback('pay_1', 's');
      expect(h.events, ['checking:true:dialog', 'checking:false:dialog', 'success:INV-1']);
    });

    test('error check running, success callback arrives: it takes over; success shown once', () async {
      final h = _H()..verifyReply = {'confirmed': true, 'invoice_no': 'INV-2'};
      h.c.begin();
      // the error resolver is parked on its first delay; the success callback arrives meanwhile
      final err = h.c.onErrorCallback();
      await h.c.onSuccessCallback('pay_1', 's');
      await err;
      expect(h.successes, 1);
      expect(h.events.where((e) => e.startsWith('success')).toList(), ['success:INV-2']);
    });

    test('success callback and error callback fired together never produce two success screens or a failure', () async {
      for (final errFirst in [true, false]) {
        final h = _H()..verifyReply = {'confirmed': true, 'invoice_no': 'I'}..activatedOnServer = true;
        h.c.begin();
        final f = errFirst
            ? [h.c.onErrorCallback(), h.c.onSuccessCallback('p', 's')]
            : [h.c.onSuccessCallback('p', 's'), h.c.onErrorCallback()];
        await Future.wait(f);
        expect(h.successes, 1, reason: 'errFirst=$errFirst');
        expect(h.failures + h.pendings, 0);
      }
    });

    test('duplicate success callbacks give one success', () async {
      final h = _H()..verifyReply = {'confirmed': true, 'invoice_no': 'I'};
      h.c.begin();
      await Future.wait([h.c.onSuccessCallback('p', 's'), h.c.onSuccessCallback('p', 's')]);
      await h.c.onSuccessCallback('p', 's');
      expect(h.successes, 1);
    });
  });

  group('defect 3 - delayed webhook / bounded polling', () {
    test('error callback, webhook lands after several checks: success, not failure', () async {
      final h = _H()..activateAfterStatusCalls = 5;
      h.c.begin();
      await h.c.onErrorCallback();
      expect(h.successes, 1);
      expect(h.failures + h.pendings, 0);
      expect(h.statusCalls, 6);
      expect(h.waited, kAutopayErrorWaits.take(5).toList());
    });

    test('success callback while verify says 202 and the webhook lands later: success', () async {
      final h = _H()..verifyReply = {'confirmed': false}..activateAfterStatusCalls = 4;
      h.c.begin();
      await h.c.onSuccessCallback('pay_1', 's');
      expect(h.successes, 1);
      expect(h.invoice, 'INV-1');
    });

    test('never confirmed: bounded polling, then PENDING (not failed)', () async {
      final h = _H();
      h.c.begin();
      await h.c.onErrorCallback();
      expect(h.pendings, 1);
      expect(h.failures + h.successes, 0);
      expect(h.statusCalls, kAutopayErrorWaits.length + 1);          // bounded
      expect(h.waited.fold<int>(0, (a, b) => a + b), kAutopayErrorWaits.fold<int>(0, (a, b) => a + b));
      expect(h.waited.fold<int>(0, (a, b) => a + b), lessThanOrEqualTo(60));
      expect(h.c.phase, AutopayCheckoutPhase.pending);
    });

    test('success callback never confirmed: bounded, ends pending', () async {
      final h = _H()..verifyReply = {'confirmed': false};
      h.c.begin();
      await h.c.onSuccessCallback('pay_1', 's');
      expect(h.pendings, 1);
      expect(h.verifyCalls, kAutopaySuccessWaits.length + 1);
      expect(h.waited.fold<int>(0, (a, b) => a + b), lessThanOrEqualTo(60));
    });

    test('network trouble while checking is "not decided yet", never a failure', () async {
      final h = _H()..verifyThrows = Exception('SocketException: offline');
      h.c.begin();
      await h.c.onSuccessCallback('pay_1', 's');
      expect(h.pendings, 1);
      expect(h.failures, 0);
    });

    test('a pending attempt can be checked again and then completes', () async {
      final h = _H();
      h.c.begin();
      await h.c.onErrorCallback();
      expect(h.c.phase, AutopayCheckoutPhase.pending);
      h.activatedOnServer = true;                                    // the webhook finally arrived
      await h.c.recheck();
      expect(h.successes, 1);
    });

    test('recheck that still finds nothing stays pending and is bounded', () async {
      final h = _H();
      h.c.begin();
      await h.c.onErrorCallback();
      final before = h.statusCalls;
      await h.c.recheck();
      expect(h.c.phase, AutopayCheckoutPhase.pending);
      expect(h.statusCalls - before, kAutopayRecheckWaits.length + 1);
    });
  });

  group('retry rules', () {
    test('no new AutoPay while a checkout is open, resolving or pending', () async {
      final h = _H();
      expect(h.c.begin(), isTrue);
      expect(h.c.begin(), isFalse);                                  // open
      final f = h.c.onErrorCallback();
      expect(h.c.blocksNewCheckout, isTrue);                         // resolving
      await f;
      expect(h.c.phase, AutopayCheckoutPhase.pending);
      expect(h.c.begin(), isFalse);                                  // pending
    });

    test('a genuine refusal from the server is a failure and a retry is allowed', () async {
      final h = _H()..verifyThrows = ApiException('payment not verified', status: 400);
      h.c.begin();
      await h.c.onSuccessCallback('pay_1', 's');
      expect(h.failures, 1);
      expect(h.c.blocksNewCheckout, isFalse);
      expect(h.c.begin(), isTrue);
    });

    test('a refusal is not final if the webhook already recorded the payment', () async {
      final h = _H()..verifyThrows = ApiException('already used', status: 409)..activatedOnServer = true;
      h.c.begin();
      await h.c.onSuccessCallback('pay_1', 's');
      expect(h.successes, 1);
      expect(h.failures, 0);
    });

    test('a clean gateway failure is checked briefly, then it is a real failure and a retry is allowed', () async {
      final h = _H();
      h.c.begin();
      await h.c.onErrorCallback(quick: true);
      expect(h.failures, 1);
      expect(h.pendings, 0);
      expect(h.waited, kAutopayQuickErrorWaits);
      expect(h.c.begin(), isTrue);
    });

    test('a clean gateway failure that the server DID record is a success (webhook beat the error)', () async {
      final h = _H()..activateAfterStatusCalls = 1;
      h.c.begin();
      await h.c.onErrorCallback(quick: true);
      expect(h.successes, 1);
      expect(h.failures, 0);
    });

    test('the checkout could not even open: nothing charged, retry allowed', () async {
      final h = _H();
      h.c.begin();
      h.c.openFailed();
      expect(h.c.blocksNewCheckout, isFalse);
      expect(h.c.begin(), isTrue);
    });

    test('after a success a new checkout may begin and starts clean', () async {
      final h = _H()..verifyReply = {'confirmed': true, 'invoice_no': 'I'};
      h.c.begin();
      await h.c.onSuccessCallback('p', 's');
      expect(h.c.begin(), isTrue);
      expect(h.c.phase, AutopayCheckoutPhase.open);
      expect(h.c.isSettled, isFalse);
    });
  });

  group('which errors get the short window', () {
    test('only unambiguous bank declines; Razorpay\'s generic error screen, back-press and empty messages get the full window', () {
      for (final m in ['Payment declined by bank', 'Insufficient balance in account', 'UPI limit exceeded']) {
        expect(autopayIsCleanDecline(m), isTrue, reason: m);
      }
      for (final m in ['Something went wrong. Please try again later.', 'Something went wrong, declined?', 'undefined', '', null, 'Payment cancelled by user', 'timeout']) {
        expect(autopayIsCleanDecline(m), isFalse, reason: '$m');
      }
    });
  });

  group('wiring in the Subscribe page', () {
    final src = File('lib/screens/merchant/merchant_screens.dart').readAsStringSync().replaceAll('\r\n', '\n');

    test('AutoPay callbacks are routed to the controller before any Pay Once code', () {
      final succ = src.substring(src.indexOf('Future<void> _onPaySuccess(PaymentSuccessResponse resp) async {\n    if (!mounted) return;\n    final payId = resp.paymentId ?? "";\n    final ordId = resp.orderId ?? _pendingOrder'));
      expect(succ.indexOf('_apc.onSuccessCallback'), greaterThan(0));
      expect(succ.indexOf('_apc.onSuccessCallback'), lessThan(succ.indexOf('Api.verifyPayment')));
      expect(src.contains('if (_apAttempt) {'), isTrue);
    });

    test('the confirming dialog is closed in exactly one guarded place and the success path never pops a route', () {
      expect(RegExp('_closeConfirmDialog\\(\\)').allMatches(src).length, 2);          // definition + the single caller
      final success = src.substring(src.indexOf('void _apOnSuccess('), src.indexOf('void _apOnPending('));
      expect(success.contains('Navigator.of(context).pop'), isFalse);
      expect(src.contains('route.isCurrent'), isTrue);
    });

    test('the set-up button is blocked while an attempt is unresolved and a pending message + Check status are shown', () {
      expect(src.contains('if (_apc.blocksNewCheckout)'), isTrue);
      expect(src.contains("ValueKey('autopay_check_status')"), isTrue);
      expect(src.contains('if (!_apc.begin())'), isTrue);
    });

    test('Pay Once still verifies through /merchant/verify-payment with 3 attempts', () {
      expect(src.contains('Api.verifyPayment(widget.token, {'), isTrue);
      expect(src.contains('attempt < 3'), isTrue);
    });
  });
}
