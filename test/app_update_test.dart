// Mandatory app update: numeric policy, fail-open fetch, blocking screen, store navigation, recheck on resume.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:offro_user/core/app_update/app_update_gate.dart';
import 'package:offro_user/core/app_update/app_update_logic.dart';
import 'package:offro_user/l10n/gen/app_localizations.dart';

AppUpdatePolicy _p({bool enforce = true, String min = '1.1.7', int build = 0, String platform = 'android', String msg = 'Please update OffrO.'}) =>
    AppUpdatePolicy(platform: platform, enforce: enforce, minVersion: min, minBuild: build, storeUrl: 'https://play.google.com/store/apps/details?id=x', message: msg);

Widget _host(Widget child) => MaterialApp(
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      home: child,
    );

void main() {
  group('version comparison is numeric', () {
    test('1.1.6 installed, minimum 1.1.6 -> works', () => expect(_p(min: '1.1.6').blocks('1.1.6', 76), isFalse));
    test('minimum 1.1.7 blocks 1.1.6', () => expect(_p(min: '1.1.7').blocks('1.1.6', 76), isTrue));
    test('minimum 1.1.7 allows 1.1.7 and newer', () {
      expect(_p(min: '1.1.7').blocks('1.1.7', 1), isFalse);
      expect(_p(min: '1.1.7').blocks('1.2.0', 1), isFalse);
    });
    test('1.10.0 is newer than 1.9.0 (not a string comparison)', () {
      expect(_p(min: '1.9.0').blocks('1.10.0', 1), isFalse);
      expect(_p(min: '1.10.0').blocks('1.9.0', 1), isTrue);
    });
    test('same version: the build number decides', () {
      expect(_p(min: '1.1.7', build: 80).blocks('1.1.7', 79), isTrue);
      expect(_p(min: '1.1.7', build: 80).blocks('1.1.7', 80), isFalse);
    });
    test('a newer version is never blocked by a higher minimum build', () => expect(_p(min: '1.1.7', build: 99).blocks('1.2.0', 1), isFalse));
    test('enforcement off or unreadable versions never block', () {
      expect(_p(enforce: false).blocks('0.0.1', 1), isFalse);
      expect(_p(min: 'bad').blocks('1.0.0', 1), isFalse);
      expect(_p().blocks('weird', 1), isFalse);
    });
  });

  group('policy fetch fails open', () {
    final ok = jsonEncode({'platform': 'android', 'enforce': true, 'min_version': '1.1.7', 'min_build': 0, 'store_url': 'https://play.google.com/x', 'message': 'm'});
    test('200 parses', () async {
      final s = AppUpdateService(baseUrl: 'https://api.test', get: (u) async {
        expect(u.toString(), 'https://api.test/app-version/policy?platform=android');
        return http.Response(ok, 200);
      });
      final p = await s.fetch('android');
      expect(p, isNotNull);
      expect(p!.minVersion, '1.1.7');
    });
    test('500, bad JSON, exception, timeout and empty base URL all give null', () async {
      expect(await AppUpdateService(baseUrl: 'https://a', get: (u) async => http.Response('x', 500)).fetch('ios'), isNull);
      expect(await AppUpdateService(baseUrl: 'https://a', get: (u) async => http.Response('not json', 200)).fetch('ios'), isNull);
      expect(await AppUpdateService(baseUrl: 'https://a', get: (u) async => throw const SocketException('down')).fetch('ios'), isNull);
      expect(await AppUpdateService(baseUrl: 'https://a', timeout: const Duration(milliseconds: 20), get: (u) => Completer0.never()).fetch('ios'), isNull);
      expect(await AppUpdateService(baseUrl: '', get: (u) async => http.Response(ok, 200)).fetch('ios'), isNull);
    });
  });

  group('checkForRequiredUpdate', () {
    test('Android and iOS use their own policy', () async {
      Future<AppUpdatePolicy?> check(AppUpdatePolicy p) =>
          checkForRequiredUpdate(installed: () async => const InstalledApp('1.1.6', 76), policy: () async => p);
      expect(await check(_p(platform: 'android', min: '1.1.7')), isNotNull);
      expect(await check(_p(platform: 'ios', min: '1.1.5')), isNull);
    });
    test('supported version -> null; policy unavailable -> null; installed unreadable -> null', () async {
      expect(await checkForRequiredUpdate(installed: () async => const InstalledApp('1.1.7', 1), policy: () async => _p(min: '1.1.7')), isNull);
      expect(await checkForRequiredUpdate(installed: () async => const InstalledApp('1.0.0', 1), policy: () async => null), isNull);
      expect(await checkForRequiredUpdate(installed: () async => null, policy: () async => _p()), isNull);
      expect(await checkForRequiredUpdate(installed: () async => const InstalledApp('1.0.0', 1), policy: () async => throw Exception('x')), isNull);
    });
  });

  group('AppUpdateGate', () {
    testWidgets('supported version: the app is shown, no update screen', (t) async {
      await t.pumpWidget(_host(AppUpdateGate(
        installed: () async => const InstalledApp('1.1.7', 76),
        policy: () async => _p(min: '1.1.7'),
        child: const Text('APP'),
      )));
      await t.pumpAndSettle();
      expect(find.text('APP'), findsOneWidget);
      expect(find.byKey(const ValueKey('mandatory_update_screen')), findsNothing);
    });

    testWidgets('policy API down: fail open', (t) async {
      await t.pumpWidget(_host(AppUpdateGate(installed: () async => const InstalledApp('1.0.0', 1), policy: () async => null, child: const Text('APP'))));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('mandatory_update_screen')), findsNothing);
    });

    testWidgets('older version: blocking screen with the admin message and only an Update Now button', (t) async {
      final opened = <String>[];
      await t.pumpWidget(_host(AppUpdateGate(
        installed: () async => const InstalledApp('1.1.6', 76),
        policy: () async => _p(msg: 'Custom admin message'),
        openStore: (u) async {
          opened.add(u);
          return true;
        },
        child: const Text('APP'),
      )));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('mandatory_update_screen')), findsOneWidget);
      expect(find.text('Update Required'), findsOneWidget);
      expect(find.text('Custom admin message'), findsOneWidget);
      expect(find.text('Update Now'), findsOneWidget);
      expect(find.text('Maybe Later'), findsNothing);
      expect(find.byType(BackButton), findsNothing);
      expect(find.byType(CloseButton), findsNothing);
      // the system back gesture cannot dismiss it
      final pop = t.widget<PopScope>(find.descendant(of: find.byKey(const ValueKey('mandatory_update_screen')), matching: find.byType(PopScope)));
      expect(pop.canPop, isFalse);
      // Update Now opens the store URL from the policy
      await t.tap(find.byKey(const ValueKey('update_now_button')));
      await t.pump();
      expect(opened, ['https://play.google.com/store/apps/details?id=x']);
    });

    testWidgets('store cannot be opened: a retry message appears, the screen stays', (t) async {
      await t.pumpWidget(_host(AppUpdateGate(
        installed: () async => const InstalledApp('1.1.6', 76),
        policy: () async => _p(),
        openStore: (u) async => false,
        child: const Text('APP'),
      )));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('update_now_button')));
      await t.pump();
      expect(find.byKey(const ValueKey('update_store_failed')), findsOneWidget);
      expect(find.byKey(const ValueKey('mandatory_update_screen')), findsOneWidget);
    });

    testWidgets('rechecks on return from the store: still old -> blocked, updated -> released', (t) async {
      var version = '1.1.6';
      var calls = 0;
      await t.pumpWidget(_host(AppUpdateGate(
        installed: () async {
          calls++;
          return InstalledApp(version, 76);
        },
        policy: () async => _p(),
        child: const Text('APP'),
      )));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('mandatory_update_screen')), findsOneWidget);

      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(calls, 2);
      expect(find.byKey(const ValueKey('mandatory_update_screen')), findsOneWidget);

      version = '1.1.7';
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('mandatory_update_screen')), findsNothing);
      expect(find.text('APP'), findsOneWidget);
    });

    testWidgets('outage after launch while blocked releases nothing wrongly: a later failed recheck fails open', (t) async {
      var down = false;
      await t.pumpWidget(_host(AppUpdateGate(
        installed: () async => const InstalledApp('1.1.6', 76),
        policy: () async => down ? null : _p(),
        child: const Text('APP'),
      )));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('mandatory_update_screen')), findsOneWidget);
      down = true;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('mandatory_update_screen')), findsNothing);
    });
  });

  group('wiring and scope (source checks)', () {
    test('the gate wraps the whole app and there is no optional-update code', () {
      final main = File('lib/main.dart').readAsStringSync();
      expect(main, contains('AppUpdateGate('));
      final code = [File('lib/core/app_update/app_update_gate.dart'), File('lib/core/app_update/app_update_logic.dart')].map((f) => f.readAsStringSync().replaceAll(RegExp(r'//.*'), '')).join('\n').toLowerCase();
      for (final w in ['maybe later', 'skip', 'dismiss']) {
        expect(code.contains(w), isFalse, reason: w);
      }
    });
  });
}

/// A future that never completes (to prove the timeout fails open).
class Completer0 {
  static Future<http.Response> never() => Future<http.Response>.delayed(const Duration(days: 1));
}
