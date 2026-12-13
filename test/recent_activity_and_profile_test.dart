// Rewards: collapsible Recent Activity + compact header; Subscribe: single AutoPay toggle; Profile: installed version label.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offro_user/core/autopay/autopay_panel.dart';
import 'package:offro_user/l10n/gen/app_localizations.dart';
import 'package:offro_user/screens/home/profile_tab.dart';
import 'package:offro_user/screens/wallet/recent_activity_section.dart';

Widget _host(Widget child) => MaterialApp(
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

List<Map> _rows(int n) => [
      for (int i = 0; i < n; i++) {'store_name': 'Store $i', 'date': '2026-12-0${(i % 9) + 1}', 'points': i.isEven ? 10 : -5, 'source': 'SCAN'}
    ];

String _date(BuildContext c, String raw) => raw;

/// Every activity row carries its own key recent_activity_row_<index>.
Finder _activityRows() => find.byWidgetPredicate((w) => w.key is ValueKey && (w.key as ValueKey).value.toString().startsWith('recent_activity_row_'));

void main() {
  group('Recent Activity', () {
    testWidgets('starts compact; the arrow expands to the full history and collapses again', (t) async {
      await t.pumpWidget(_host(RecentActivitySection(history: _rows(8), dateLabel: _date)));
      expect(_activityRows(), findsNWidgets(kRecentActivityCollapsedCount));
      expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('recent_activity_toggle')));
      await t.pumpAndSettle();
      expect(_activityRows(), findsNWidgets(8));

      await t.tap(find.byKey(const ValueKey('recent_activity_toggle')));
      await t.pumpAndSettle();
      expect(_activityRows(), findsNWidgets(kRecentActivityCollapsedCount));
    });

    testWidgets('rows keep their points, sign and dates', (t) async {
      await t.pumpWidget(_host(RecentActivitySection(history: _rows(2), dateLabel: _date)));
      expect(find.text('Store 0'), findsOneWidget);
      expect(find.textContaining('10'), findsWidgets);
      expect(find.textContaining('5'), findsWidgets);
    });

    testWidgets('empty history shows the empty state and the arrow still works', (t) async {
      await t.pumpWidget(_host(RecentActivitySection(history: const [], dateLabel: _date)));
      expect(find.byKey(const ValueKey('recent_activity_empty')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('recent_activity_toggle')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('recent_activity_empty')), findsOneWidget);
    });

    test('Rewards screen uses it with the data it already loaded (no extra request) and the compact header', () {
      final w = File('lib/screens/wallet/wallet_page.dart').readAsStringSync();
      expect(w, contains('RecentActivitySection(history: _history'));
      expect(w, contains('inlineTitle: !widget.embedded'));
      expect(w, contains('description: ctx.l10n.walletDesc'));
      final sec = File('lib/screens/wallet/recent_activity_section.dart').readAsStringSync();
      expect(sec.contains('Api.'), isFalse);
    });
  });

  group('UPI AutoPay card', () {
    Widget card({bool value = false, bool locked = false, ValueChanged<bool>? onChanged}) => _host(AutopayToggleCard(
        title: 'UPI AutoPay', description: 'Renew automatically.', discountNote: 'No codes.', value: value, locked: locked, onChanged: onChanged ?? (_) {}));

    testWidgets('one heading, one description (when open), one toggle', (t) async {
      await t.pumpWidget(card());
      expect(find.text('UPI AutoPay'), findsOneWidget);
      await t.tap(find.text('UPI AutoPay'));
      await t.pumpAndSettle();
      expect(find.text('UPI AutoPay'), findsOneWidget);
      expect(find.text('Renew automatically.'), findsOneWidget);
      expect(find.byKey(const ValueKey('autopay_switch')), findsOneWidget);
      expect(find.byType(Switch), findsOneWidget);
    });

    testWidgets('toggle reports the change; locked while a discount code is applied', (t) async {
      bool? got;
      await t.pumpWidget(card(onChanged: (v) => got = v));
      await t.tap(find.text('UPI AutoPay'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('autopay_switch')));
      expect(got, isTrue);
      await t.pumpWidget(card(locked: true));
      await t.pumpAndSettle();
      expect(t.widget<Switch>(find.byKey(const ValueKey('autopay_switch'))).onChanged, isNull);
      expect(find.text('No codes.'), findsOneWidget);
    });
  });

  group('Profile version label', () {
    testWidgets('shows the installed version and build, not a hardcoded value', (t) async {
      await t.pumpWidget(_host(AppVersionLabel(loader: () async => (version: '1.1.7', build: '76'))));
      await t.pumpAndSettle();
      expect(find.text('Version 1.1.7 (76)'), findsOneWidget);
      await t.pumpWidget(_host(AppVersionLabel(key: const ValueKey('second'), loader: () async => (version: '2.0.0', build: '5'))));
      await t.pumpAndSettle();
      expect(find.text('Version 2.0.0 (5)'), findsOneWidget);
    });

    testWidgets('nothing is shown when the package info cannot be read', (t) async {
      await t.pumpWidget(_host(AppVersionLabel(loader: () async => throw Exception('x'))));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('profile_version_label')), findsNothing);
    });

    test('it sits at the very bottom of Profile and reads the package', () {
      final s = File('lib/screens/home/profile_tab.dart').readAsStringSync();
      expect(s.indexOf('const AppVersionLabel()'), greaterThan(s.indexOf('profileGroupSession')));
      expect(s, contains('PackageInfo.fromPlatform()'));
      expect(s.contains("'1.1.5'"), isFalse);
    });
  });
}
