import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offro_user/core/pay_by_points/pay_by_points_logic.dart';
import 'package:offro_user/core/pay_by_points/pay_by_points_panel.dart';
import 'package:offro_user/core/pricing/country_money.dart' show ApiException;
import 'package:offro_user/l10n/gen/app_localizations.dart';

Widget _host(Widget child, {Locale locale = const Locale('en')}) => MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

void main() {
  group('requirement and balance come from the server / existing Rewards wallet', () {
    test('points required is read from the plan, never defaulted', () {
      expect(pointsRequiredOf({'points_required': 50}), 50);
      expect(pointsRequiredOf({'points_required': '120'}), 120);
      expect(pointsRequiredOf({'points_required': 0}), 0);
      expect(pointsRequiredOf({'price': 499}), 0);
      expect(pointsRequiredOf(null), 0);
      expect(pointsRequiredOf({'points_required': -5}), 0);
    });
    test('available points use the existing wallet response; a failed refresh is null, not 0', () {
      expect(availablePointsFrom({'total_points': 70}), 70);
      expect(availablePointsFrom({'visit_points': 40, 'pool_points': 10}), 50);
      expect(availablePointsFrom({}), isNull);
      expect(availablePointsFrom(null), isNull);
    });
  });

  group('toggle rules', () {
    test('sufficient points: toggle usable, no shortfall', () {
      const o = PointsOption(50, 80);
      expect(o.offered && o.canUse, isTrue);
      expect(o.shortfall, 0);
      expect(payByPointsEffective(userChoice: true, option: o), isTrue);
      expect(payByPointsEffective(userChoice: false, option: o), isFalse);
    });
    test('insufficient points: toggle cannot be enabled and the shortfall is exact', () {
      const o = PointsOption(50, 30);
      expect(o.canUse, isFalse);
      expect(o.shortfall, 20);
      expect(payByPointsEffective(userChoice: true, option: o), isFalse);
    });
    test('zero points keeps it disabled; not loaded is never usable; plan without points is not offered', () {
      expect(const PointsOption(50, 0).canUse, isFalse);
      expect(const PointsOption(50, 0).shortfall, 50);
      expect(const PointsOption(50, null).canUse, isFalse);
      expect(const PointsOption(50, null).shortfall, 0);
      expect(const PointsOption(0, 500).offered, isFalse);
    });
    test('changing to a plan that needs more points switches a previous choice off', () {
      expect(payByPointsEffective(userChoice: true, option: const PointsOption(50, 100)), isTrue);
      expect(payByPointsEffective(userChoice: true, option: const PointsOption(450, 100)), isFalse);
    });
  });

  group('request', () {
    test('body carries no discount code, no AutoPay flag and no amount', () {
      final b = payByPointsBody(storeId: 's1', plan: '1month', fromDate: '2026-12-20', requestId: 'pts-abc', expectedRequired: 50, expectedAvailable: 80);
      expect(b.keys.toSet(), {'store_id', 'plan', 'from_date', 'request_id', 'expected_required', 'expected_available'});
    });
    test('request ids are unique, safe characters and long enough for the server', () {
      final ids = {for (var i = 0; i < 50; i++) newPointsRequestId()};
      expect(ids.length, 50);
      for (final id in ids) {
        expect(RegExp(r'^[A-Za-z0-9_\-]{8,64}$').hasMatch(id), isTrue, reason: id);
      }
    });
    test('server failures are classified; only an answered request is definitive', () {
      expect(classifyPointsFailure(const ApiException('x', code: 'insufficient_points', status: 409)), PointsFailure.insufficient);
      expect(classifyPointsFailure(const ApiException('x', code: 'points_changed', status: 409)), PointsFailure.changed);
      expect(classifyPointsFailure(Exception('socket')), PointsFailure.other);
      expect(isDefinitiveAnswer(const ApiException('x', code: 'points_changed', status: 409)), isTrue);
      expect(isDefinitiveAnswer(const ApiException('x', code: 'points_activation_failed', status: 409)), isTrue);
      expect(isDefinitiveAnswer(Exception('socket')), isFalse);
    });
    test('HTTP 500 and other ambiguous answers never clear the request id', () {
      expect(isDefinitiveAnswer(const ApiException('x', code: 'points_processing_error', status: 500)), isFalse);
      expect(isDefinitiveAnswer(const ApiException('boom', status: 500)), isFalse);
      expect(isDefinitiveAnswer(const ApiException('x', code: 'points_unavailable', status: 503)), isFalse);
      expect(isDefinitiveAnswer(const ApiException('x', code: 'points_in_progress', status: 409)), isFalse);
      expect(isDefinitiveAnswer(const ApiException('x', status: 502)), isFalse);
      expect(isDefinitiveAnswer(const ApiException('x')), isFalse);
      // even a known code is not definitive when it arrives with a 5xx status (a proxy / unexpected path)
      expect(isDefinitiveAnswer(const ApiException('x', code: 'points_changed', status: 500)), isFalse);
    });
  });

  group('Recent Activity', () {
    test('a points payment is a negative row; reversals positive; other ledger rows are ignored', () {
      final history = [
        {'store_name': 'Cafe', 'date': '2026-12-01T10:00:00', 'points': 10},
      ];
      final ledger = [
        {'source': 'STORE_SUBSCRIPTION', 'points': 50, 'description': '1 Month Store Subscription', 'date_iso': '2026-12-10T10:00:00'},
        {'source': 'STORE_SUBSCRIPTION_REVERSAL', 'points': 50, 'description': 'x', 'date_iso': '2026-12-10T10:01:00'},
        {'source': '', 'points': 200, 'description': 'Gift Voucher Redeemed', 'date_iso': '2026-12-11T10:00:00'},
      ];
      final out = mergePointsActivity(history, ledger, spendTitle: 'Store Subscription', reversalTitle: 'Store Subscription Reversal');
      expect(out.length, 3);
      expect((out[0] as Map)['points'], 50);
      expect((out[1] as Map)['points'], -50);
      expect((out[1] as Map)['store_name'], 'Store Subscription');
      expect((out[1] as Map)['description'], '1 Month Store Subscription');
      expect((out[2] as Map)['store_name'], 'Cafe');
      expect(activityPointsLabel(-50), '-50');
      expect(activityPointsLabel(10), '+10');
    });
    test('repeated merges / overlapping refreshes never duplicate a Store Subscription row', () {
      final ledger = [
        {'source': 'STORE_SUBSCRIPTION', 'points': 50, 'subscription_id': 'sub1', 'description': '1 Month Store Subscription', 'date_iso': '2026-12-10T10:00:00'},
        {'source': 'STORE_SUBSCRIPTION', 'points': 50, 'subscription_id': 'sub1', 'description': '1 Month Store Subscription', 'date_iso': '2026-12-10T10:00:00'},
      ];
      final base = [
        {'store_name': 'Referral', 'date': '2026-12-09T10:00:00', 'points': 50, 'source': 'SHARE_AND_EARN'},
        {'store_name': 'Cafe', 'date': '2026-12-01T10:00:00', 'points': 10},
      ];
      var out = mergePointsActivity(base, ledger, spendTitle: 'S', reversalTitle: 'R');
      for (var i = 0; i < 3; i++) {
        out = mergePointsActivity(out, ledger, spendTitle: 'S', reversalTitle: 'R');   // the same load merged again
      }
      expect(out.where((r) => (r as Map)['source'] == 'STORE_SUBSCRIPTION').length, 1);
      expect(out.length, 3);                                                              // referral + scan rows preserved
      expect(out.where((r) => (r as Map)['source'] == 'SHARE_AND_EARN').length, 1);
      // a later payment for another subscription is a different row
      final more = [...ledger, {'source': 'STORE_SUBSCRIPTION', 'points': 50, 'subscription_id': 'sub2', 'date_iso': '2026-12-11T10:00:00'}];
      expect(mergePointsActivity(out, more, spendTitle: 'S', reversalTitle: 'R').length, 4);
    });
    test('no points rows -> the same list instance (nothing changes for other users)', () {
      final h = [{'store_name': 'Cafe', 'date': '2026-12-01', 'points': 5}];
      expect(identical(mergePointsActivity(h, const [], spendTitle: 'a', reversalTitle: 'b'), h), isTrue);
    });
  });

  group('panel', () {
    testWidgets('shows title, text, required and available points; switch works when sufficient', (t) async {
      var on = false;
      await t.pumpWidget(_host(StatefulBuilder(builder: (c, set) => PayByPointsPanel(
          option: const PointsOption(50, 80), value: on, onChanged: (v) => set(() => on = v)))));
      expect(find.text('Pay by Points'), findsOneWidget);
      expect(find.text('Use your earned OffRO reward points to subscribe your store.'), findsOneWidget);
      // Small rounded pills with their label below.
      expect(find.descendant(of: find.byKey(const ValueKey('pay_by_points_required')), matching: find.text('50 Points')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('pay_by_points_available')), matching: find.text('80 Points')), findsOneWidget);
      expect(find.text('Required'), findsOneWidget);
      expect(find.text('Available'), findsOneWidget);
      expect(find.byKey(const ValueKey('pay_by_points_shortfall')), findsNothing);
      await t.tap(find.byKey(const ValueKey('pay_by_points_switch')));
      await t.pump();
      expect(on, isTrue);
    });
    testWidgets('insufficient: switch is disabled, cannot be turned on, shortfall message shown', (t) async {
      var on = false;
      await t.pumpWidget(_host(PayByPointsPanel(option: const PointsOption(50, 30), value: false, onChanged: (v) => on = v)));
      expect(find.text('You need 20 more points to subscribe using rewards.'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('pay_by_points_switch')), warnIfMissed: false);
      await t.pump();
      expect(on, isFalse);
      final sw = t.widget<SwitchListTile>(find.byKey(const ValueKey('pay_by_points_switch')));
      expect(sw.onChanged, isNull);
    });
    testWidgets('zero balance keeps the switch disabled; Arabic text renders RTL', (t) async {
      await t.pumpWidget(_host(PayByPointsPanel(option: const PointsOption(50, 0), value: false, onChanged: (_) {}), locale: const Locale('ar')));
      expect(t.widget<SwitchListTile>(find.byKey(const ValueKey('pay_by_points_switch'))).onChanged, isNull);
      expect(find.text('الدفع بالنقاط'), findsOneWidget);
      expect(Directionality.of(t.element(find.byKey(const ValueKey('pay_by_points_card')))), TextDirection.rtl);
    });
  });

  group('Subscribe Store wiring (source checks)', () {
    final src = File('lib/screens/merchant/merchant_screens.dart').readAsStringSync();
    final page = src.substring(src.indexOf('class _SubscribeState'));
    test('Pay by Points sits after Total Payable and before UPI AutoPay', () {
      final total = page.indexOf('l10n.bizTotalPayable');
      final panel = page.indexOf('PayByPointsPanel(');
      final autopay = page.indexOf("ValueKey('autopay_switch')");
      expect(total, greaterThan(0));
      expect(panel, greaterThan(total));
      expect(autopay, greaterThan(panel));
    });
    test('UPI AutoPay and the discount section are hidden (not deleted) while points are on', () {
      expect(page.contains('_usePoints ? const SizedBox'), isTrue);
      expect(page.contains('bizHaveADiscountCode'), isTrue);
      expect(page.contains("ValueKey('autopay_switch')"), isTrue);
      expect(page.contains('bool get _useAutopay => !_usePoints &&'), isTrue);
    });
    test('the points payment uses its own endpoint, never Razorpay / AutoPay / discount', () {
      final start = page.indexOf('Future<void> _subscribeWithPoints()');
      final end = page.indexOf('Future<void> _loadAutopay()');
      final body = page.substring(start, end);
      expect(body.contains('Api.subscribeWithPoints'), isTrue);
      expect(body.contains('_razorpay'), isFalse);
      expect(body.contains('autopay'), isFalse);
      expect(body.contains('discount'), isFalse);
      expect(body.contains('RewardsState.instance.markChanged()'), isTrue);
      expect(body.contains('_ptsBusy'), isTrue);
    });
  });

  group('Rewards screen loading lifecycle (source checks)', () {
    final w = File('lib/screens/wallet/wallet_page.dart').readAsStringSync();
    test('only the newest load may change the activity list', () {
      expect(w.contains('final gen = ++_loadGen;'), isTrue);
      expect(RegExp(r'if \(stale\(\)\) return;').allMatches(w).length, greaterThanOrEqualTo(3));
    });
  });

  group('translations', () {
    const keys = ['payByPointsTitle', 'payByPointsDesc', 'payByPointsRequired', 'payByPointsAvailable', 'payByPointsShortfall',
      'payByPointsChanged', 'payByPointsActivityTitle', 'payByPointsReversalTitle', 'payByPointsPillValue', 'payByPointsAvailableLabel',
      'payByPointsRequiredLabel'];
    test('every key exists in English and Arabic ARB files with the same placeholders', () {
      final en = jsonDecode(File('lib/l10n/app_en.arb').readAsStringSync()) as Map;
      final ar = jsonDecode(File('lib/l10n/app_ar.arb').readAsStringSync()) as Map;
      for (final k in keys) {
        expect(en.containsKey(k), isTrue, reason: k);
        expect(ar.containsKey(k), isTrue, reason: k);
        final ph = RegExp(r'\{(\w+)\}');
        expect(ph.allMatches('${ar[k]}').map((m) => m.group(1)).toSet(), ph.allMatches('${en[k]}').map((m) => m.group(1)).toSet(), reason: k);
      }
    });
  });
}
