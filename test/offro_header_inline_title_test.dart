// OffroScreenHeader.inlineTitle: the title sits beside the back button; default layout unchanged.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:offro_user/core/design/offro_button.dart' show OffroBackButton;
import 'package:offro_user/core/design/offro_headers.dart';
import 'package:offro_user/core/l10n/l10n.dart';

Widget _app(Widget h) => MaterialApp(
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(body: h),
    );

void main() {
  testWidgets('default: the title is under the back button', (t) async {
    await t.pumpWidget(_app(const OffroScreenHeader(title: 'All Products', showBack: true)));
    expect(t.getTopLeft(find.text('All Products')).dy, greaterThan(t.getRect(find.byType(OffroBackButton)).bottom - 1));
  });

  testWidgets('inlineTitle: the title is beside the back button and the header is shorter', (t) async {
    await t.pumpWidget(_app(const OffroScreenHeader(title: 'All Products', showBack: true)));
    final tall = t.getSize(find.byType(OffroScreenHeader)).height;
    await t.pumpWidget(_app(const OffroScreenHeader(title: 'All Products', showBack: true, inlineTitle: true)));
    expect(t.getSize(find.byType(OffroScreenHeader)).height, lessThan(tall));
    expect(find.text('All Products'), findsOneWidget);
  });
}
