import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offro_user/l10n/gen/app_localizations.dart';
import 'package:offro_user/core/autopay/autopay_logic.dart';
import 'package:offro_user/core/autopay/autopay_panel.dart';
import 'package:offro_user/screens/payment/payment_success_screen.dart';

const _t = AutopayStrings(false);
const _active = AutopayStatus(status: 'active', activated: true, invoiceNo: 'LS-1');

class _Fake {
  int cancelCalls = 0;
  AutopayCancelOutcome outcome = AutopayCancelOutcome.cancelled;
  AutopayStatus? status = _active;
  Future<AutopayStatus?> load() async => status;
  Future<AutopayCancelOutcome> cancel() async {
    cancelCalls++;
    await Future<void>.delayed(const Duration(milliseconds: 10));
    if (outcome == AutopayCancelOutcome.cancelled) status = const AutopayStatus(status: 'cancelled', activated: true);
    return outcome;
  }
}

Widget _host(_Fake f, {VoidCallback? onDone, bool withPanel = true}) => MaterialApp(
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      home: PaymentSuccessScreen(
        storeName: 'zvs',
        invoiceNo: 'LS-1',
        onDone: onDone ?? () {},
        extraSection: withPanel ? AutopayPanel(loadStatus: f.load, cancel: f.cancel, strings: _t) : null,
      ),
    );

Future<void> _openDialog(WidgetTester w) async {
  await w.tap(find.byKey(const ValueKey('autopay_cancel_button')));
  await w.pumpAndSettle();
}

void _tw(String name, Future<void> Function(WidgetTester) body, {Size size = const Size(400, 800)}) {
  testWidgets(name, (w) async {
    w.view.physicalSize = size;
    w.view.devicePixelRatio = 1;
    addTearDown(w.view.reset);
    await body(w);
  });
}

void main() {
  _tw('small screen: nothing overflows and every button is reachable by scrolling', (w) async {
    final f = _Fake();
    await w.pumpWidget(_host(f));
    await w.pumpAndSettle();
    expect(w.takeException(), isNull);
    await w.ensureVisible(find.byKey(const ValueKey('autopay_cancel_button')));
    await w.ensureVisible(find.byKey(const ValueKey('autopay_ok_button')));
    await w.ensureVisible(find.text('Back to Home'));
    expect(w.takeException(), isNull);
  }, size: const Size(320, 480));

  _tw('shows status Active with both buttons, and keeps invoice + Back to Home', (w) async {
    await w.pumpWidget(_host(_Fake()));
    await w.pumpAndSettle();
    expect(find.text('AutoPay mandate status'), findsOneWidget);
    expect(find.byKey(const ValueKey('autopay_status_text')), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);
    expect(find.text('Cancel AutoPay'), findsOneWidget);
    expect(find.text('OK – Continue'), findsOneWidget);
    expect(find.textContaining('LS-1'), findsWidgets);
  });

  _tw('cancel asks first with the exact wording and sends nothing yet', (w) async {
    final f = _Fake();
    await w.pumpWidget(_host(f));
    await w.pumpAndSettle();
    await _openDialog(w);
    expect(find.text('Are you sure you want to cancel AutoPay? Your current purchase and successful payment will remain valid. Only future automatic payments will be stopped.'), findsOneWidget);
    expect(find.text('Go Back'), findsOneWidget);
    expect(find.text('Yes, Cancel AutoPay'), findsOneWidget);
    expect(f.cancelCalls, 0);
  });

  _tw('Go Back keeps AutoPay active and calls nothing', (w) async {
    final f = _Fake();
    await w.pumpWidget(_host(f));
    await w.pumpAndSettle();
    await _openDialog(w);
    await w.tap(find.byKey(const ValueKey('autopay_go_back')));
    await w.pumpAndSettle();
    expect(f.cancelCalls, 0);
    expect(find.text('Active'), findsOneWidget);
    expect(find.text('Cancelled'), findsNothing);
  });

  _tw('confirming cancels once and only then shows Cancelled', (w) async {
    final f = _Fake();
    await w.pumpWidget(_host(f));
    await w.pumpAndSettle();
    await _openDialog(w);
    await w.tap(find.byKey(const ValueKey('autopay_confirm_cancel')));
    await w.pump();
    expect(find.text('Cancelled'), findsNothing); // still waiting for the backend
    expect(find.text('Active'), findsOneWidget);
    await w.pumpAndSettle();
    expect(f.cancelCalls, 1);
    expect(find.text('Cancelled'), findsOneWidget);
    expect(find.text(_t.cancelledDone), findsOneWidget);
    expect(find.byKey(const ValueKey('autopay_cancel_button')), findsNothing); // no second cancel possible
  });

  _tw('a failed cancellation never shows Cancelled and can be retried', (w) async {
    final f = _Fake()..outcome = AutopayCancelOutcome.failed;
    await w.pumpWidget(_host(f));
    await w.pumpAndSettle();
    await _openDialog(w);
    await w.tap(find.byKey(const ValueKey('autopay_confirm_cancel')));
    await w.pumpAndSettle();
    expect(find.text('Cancelled'), findsNothing);
    expect(find.text('Active'), findsOneWidget);
    expect(find.text(_t.cancelFailed), findsOneWidget);
    expect(find.byKey(const ValueKey('autopay_cancel_button')), findsOneWidget);
  });

  _tw('an unconfirmed (pending) cancellation is not shown as Cancelled', (w) async {
    final f = _Fake()..outcome = AutopayCancelOutcome.pending;
    await w.pumpWidget(_host(f));
    await w.pumpAndSettle();
    await _openDialog(w);
    await w.tap(find.byKey(const ValueKey('autopay_confirm_cancel')));
    await w.pumpAndSettle();
    expect(find.text('Cancelled'), findsNothing);
    expect(find.text(_t.cancelPending), findsOneWidget);
  });

  _tw('OK – Continue keeps the mandate active, cancels nothing, Back to Home still works', (w) async {
    final f = _Fake();
    var done = 0;
    await w.pumpWidget(_host(f, onDone: () => done++));
    await w.pumpAndSettle();
    await w.tap(find.byKey(const ValueKey('autopay_ok_button')));
    await w.pumpAndSettle();
    expect(f.cancelCalls, 0);
    expect(find.text('Active'), findsOneWidget);
    expect(find.byKey(const ValueKey('autopay_stay_active')), findsOneWidget);
    await w.tap(find.text('Back to Home'));
    expect(done, 1);
  });

  _tw('no AutoPay section for Pay Once / other flows (no extraSection)', (w) async {
    await w.pumpWidget(_host(_Fake(), withPanel: false));
    await w.pumpAndSettle();
    expect(find.byKey(const ValueKey('autopay_panel')), findsNothing);
    expect(find.text('Back to Home'), findsOneWidget);
  });

  _tw('no mandate / unreadable status hides the section', (w) async {
    await w.pumpWidget(_host(_Fake()..status = null));
    await w.pumpAndSettle();
    expect(find.byKey(const ValueKey('autopay_panel')), findsNothing);
  });

  test('no success screen shows an AutoPay section any more (management lives under Accounts); the screens themselves are untouched', () {
    final src = File('lib/screens/merchant/merchant_screens.dart').readAsStringSync().replaceAll('\r\n', '\n');
    expect(RegExp('extraSection:').allMatches(src).length, 0);
    expect(src.contains('AutopayPanel'), isFalse);
    expect(RegExp('PaymentSuccessScreen\\(').allMatches(src).length, 3);
    final err = src.substring(src.indexOf('void _onPayError(PaymentFailureResponse resp) {\n    if (_apAttempt)'));
    expect(err.contains('_apc.onErrorCallback'), isTrue);   // AutoPay error callbacks go to the checkout controller, never the Pay Once code
  });

  group('autopayRunCancel', () {
    Future<AutopayStatus?> st(String s) async => AutopayStatus(status: s);
    test('cancelled only when backend confirms and status agrees', () async {
      expect(await autopayRunCancel(call: () async => {'status': 'cancelled'}, status: () => st('cancelled')), AutopayCancelOutcome.cancelled);
      expect(await autopayRunCancel(call: () async => {'status': 'cancelled', 'already_cancelled': true}, status: () => st('cancelled')), AutopayCancelOutcome.cancelled);
    });
    test('a status that contradicts is pending, not cancelled', () async {
      expect(await autopayRunCancel(call: () async => {'status': 'cancelled'}, status: () => st('active')), AutopayCancelOutcome.pending);
    });
    test('202 cancelling is pending', () async {
      expect(await autopayRunCancel(call: () async => {'status': 'cancelling'}, status: () => st('active')), AutopayCancelOutcome.pending);
    });
    test('errors and unknown answers are failures', () async {
      expect(await autopayRunCancel(call: () async => throw Exception('502'), status: () => st('active')), AutopayCancelOutcome.failed);
      expect(await autopayRunCancel(call: () async => {}, status: () => st('active')), AutopayCancelOutcome.failed);
    });
  });
}
