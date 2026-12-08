// Profile > Contact OffrO sheet: the associate option only when the server found one; support is always there.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:offro_user/core/l10n/l10n.dart';
import 'package:offro_user/core/widgets/contact_offro_sheet.dart';

Widget _app(Widget child, {Locale locale = const Locale('en')}) => MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(body: child),
    );

void main() {
  test('wa.me digits: only a plausible number is used', () {
    expect(contactOffroWaDigits('+91 98765-00001'), '919876500001');
    expect(contactOffroWaDigits(''), '');
    expect(contactOffroWaDigits('12'), '');
  });

  testWidgets('associate found: both options; tapping the associate opens wa.me/<digits>', (t) async {
    Uri? opened;
    await t.pumpWidget(_app(ContactOffroSheet(
        associateWhatsapp: '919876500001', onSupport: () async {}, debugLaunch: (u) async => opened = u)));
    await t.pumpAndSettle();
    expect(find.text('Chat with OffrO Associates'), findsOneWidget);
    expect(find.text('Chat with Customer Support'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('contact_associate')));
    await t.pump();
    expect(opened.toString(), 'https://wa.me/919876500001');
  });

  testWidgets('no associate for the city: only Customer Support is shown', (t) async {
    var supportTaps = 0;
    await t.pumpWidget(_app(ContactOffroSheet(associateWhatsapp: '', onSupport: () async => supportTaps++)));
    await t.pumpAndSettle();
    expect(find.text('Chat with OffrO Associates'), findsNothing);
    expect(find.text('Chat with Customer Support'), findsOneWidget);
  });

  testWidgets('both options are in the FIRST frame (nothing appears later)', (t) async {
    await t.pumpWidget(_app(ContactOffroSheet(associateWhatsapp: '919876500001', onSupport: () async {})));
    expect(find.text('Chat with OffrO Associates'), findsOneWidget);
    expect(find.text('Chat with Customer Support'), findsOneWidget);
  });

  testWidgets('Arabic strings are used', (t) async {
    await t.pumpWidget(_app(ContactOffroSheet(associateWhatsapp: '919876500001', onSupport: () async {}),
        locale: const Locale('ar')));
    await t.pumpAndSettle();
    expect(find.text('الدردشة مع مندوبي OffrO'), findsOneWidget);
    expect(find.text('الدردشة مع دعم العملاء'), findsOneWidget);
  });
}
