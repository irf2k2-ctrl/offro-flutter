// The Disclaimer note of Browse All / Product Detail: nothing is hardcoded (text comes from the loader = Api.getDisclaimer), at most two
// lines with "Read more" and an (i) icon, a scrollable dialog with Okay, nothing at all when there is no text. No network.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:offro_user/core/design/offro_tokens.dart' show OffroColors;
import 'package:offro_user/core/l10n/l10n.dart';
import 'package:offro_user/core/widgets/disclaimer_note.dart';

final String longText = List.generate(40, (i) => 'Listing $i is provided by a third party seller.').join(' ');
const shortText = 'Short note.';

Widget host(DisclaimerLoader loader, {Locale locale = const Locale('en'), double width = 360}) => MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(body: Align(alignment: Alignment.topCenter, child: SizedBox(width: width, child: SingleChildScrollView(child: DisclaimerNote(loader: loader))))),
    );

// The note's TEXT only (key disclaimer_text). Not every RichText under the note: the (i) Icon is a RichText as well (one glyph).
Finder noteText() => find.descendant(of: find.byKey(const Key('disclaimer_text')), matching: find.byType(RichText));

String allText(WidgetTester t) => t.widgetList<RichText>(noteText()).map((r) => r.text.toPlainText()).join(' ');

// The "Read more" span of the note carries the tap recognizer (it is the link at the end of the shortened text).
TapGestureRecognizer? readMoreRecognizer(WidgetTester t) {
  TapGestureRecognizer? found;
  void walk(InlineSpan s) {
    if (s is TextSpan) {
      if (s.recognizer is TapGestureRecognizer) found = s.recognizer as TapGestureRecognizer;
      s.children?.forEach(walk);
    }
  }
  for (final r in t.widgetList<RichText>(noteText())) {
    walk(r.text);
  }
  return found;
}

TextSpan readMoreSpan(WidgetTester t) {
  TextSpan? found;
  void walk(InlineSpan s) {
    if (s is TextSpan) {
      if (s.recognizer is TapGestureRecognizer) found = s;
      s.children?.forEach(walk);
    }
  }
  for (final r in t.widgetList<RichText>(noteText())) {
    walk(r.text);
  }
  return found!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(DisclaimerCache.clear);

  testWidgets('no text -> nothing at all is shown', (t) async {
    await t.pumpWidget(host(() async => ''));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('disclaimer_note')), findsNothing);
    expect(find.byKey(const Key('disclaimer_info_icon')), findsNothing);
  });

  testWidgets('a failing request shows nothing and does not crash', (t) async {
    await t.pumpWidget(host(() async => throw Exception('network')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('disclaimer_note')), findsNothing);
  });

  testWidgets('long text: bold label, shortened to two lines, bold dark-green Read more right after the ellipsis, (i) icon', (t) async {
    await t.pumpWidget(host(() async => longText));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('disclaimer_note')), findsOneWidget);
    expect(find.byKey(const Key('disclaimer_info_icon')), findsOneWidget);
    final text = allText(t);
    expect(text.startsWith('Disclaimer:'), isTrue);
    expect(text.endsWith('\u00A0Read\u00A0more'), isTrue);              // one unbreakable unit: never alone on a line
    expect(text.contains('…\u00A0Read\u00A0more'), isTrue);            // immediately after the ellipsis
    final more = readMoreSpan(t);
    expect(more.style!.fontWeight, FontWeight.w700);
    expect(more.style!.color, OffroColors.primary);
    expect(more.style!.decoration, isNot(TextDecoration.underline));
    expect(text.contains('…'), isTrue);
    expect(text.length, lessThan(longText.length));
    expect(readMoreRecognizer(t), isNotNull);
    final box = t.renderObject<RenderBox>(noteText().first);
    expect(box.size.height, lessThan(2 * 11.5 * 1.4 * 1.5 + 4));           // at most about two lines
  });

  testWidgets('the note sits in a mint-green box with a border and rounded corners', (t) async {
    await t.pumpWidget(host(() async => longText));
    await t.pumpAndSettle();
    final box = t.widget<Container>(find.byKey(const Key('disclaimer_box')));
    final d = box.decoration! as BoxDecoration;
    expect(d.color, OffroColors.mint);
    expect(d.border, isNotNull);
    expect((d.borderRadius! as BorderRadius).topLeft.x, greaterThan(0));
  });

  testWidgets('Arabic: the same mint box, content right-aligned (start edge = right)', (t) async {
    await t.pumpWidget(host(() async => 'نص تجريبي طويل ' * 60, locale: const Locale('ar')));
    await t.pumpAndSettle();
    final d = t.widget<Container>(find.byKey(const Key('disclaimer_box'))).decoration! as BoxDecoration;
    expect(d.color, OffroColors.mint);
    final boxRect = t.getRect(find.byKey(const Key('disclaimer_box')));
    final textRect = t.getRect(find.byKey(const Key('disclaimer_text')));
    expect(boxRect.right - textRect.right, lessThan(textRect.left - boxRect.left));   // text hugs the right edge
  });

  testWidgets('short text: shown in full, no Read more link, the icon still opens the dialog', (t) async {
    await t.pumpWidget(host(() async => shortText));
    await t.pumpAndSettle();
    expect(allText(t), 'Disclaimer: $shortText');
    expect(readMoreRecognizer(t), isNull);
    await t.tap(find.byKey(const Key('disclaimer_info_icon')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('disclaimer_dialog')), findsOneWidget);
  });

  testWidgets('the (i) icon opens the full text; Okay closes it', (t) async {
    await t.pumpWidget(host(() async => longText));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('disclaimer_info_icon')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('disclaimer_dialog')), findsOneWidget);
    expect(find.textContaining('Listing 39 is provided', findRichText: true), findsOneWidget);       // the END of the text: the complete content
    expect(find.byType(SingleChildScrollView), findsWidgets);
    await t.tap(find.byKey(const Key('disclaimer_okay')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('disclaimer_dialog')), findsNothing);
  });

  testWidgets('tapping Read more opens the same dialog', (t) async {
    await t.pumpWidget(host(() async => longText));
    await t.pumpAndSettle();
    readMoreRecognizer(t)!.onTap!();
    await t.pumpAndSettle();
    expect(find.byKey(const Key('disclaimer_dialog')), findsOneWidget);
    expect(find.text('Okay'), findsOneWidget);
  });

  testWidgets('Arabic: Arabic labels and right-to-left layout', (t) async {
    await t.pumpWidget(host(() async => 'نص تجريبي طويل ' * 60, locale: const Locale('ar')));
    await t.pumpAndSettle();
    expect(allText(t).startsWith('إخلاء المسؤولية:'), isTrue);
    expect(allText(t).endsWith('\u00A0اقرأ\u00A0المزيد'), isTrue);
    expect(allText(t).contains('…\u00A0اقرأ\u00A0المزيد'), isTrue);
    expect(readMoreSpan(t).style!.color, OffroColors.primary);
    expect(Directionality.of(t.element(find.byKey(const Key('disclaimer_note')))), TextDirection.rtl);
  });

  testWidgets('the text is cached per language, so a second screen does not ask again', (t) async {
    var calls = 0;
    Future<String> loader() async { calls++; return shortText; }
    await t.pumpWidget(host(loader));
    await t.pumpAndSettle();
    await t.pumpWidget(host(loader));
    await t.pumpAndSettle();
    expect(calls, 1);
    expect(find.byKey(const Key('disclaimer_note')), findsOneWidget);
  });

  testWidgets('an empty or failed answer is not cached, so new content shows up on the next open', (t) async {
    var text = '';
    await t.pumpWidget(host(() async => text));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('disclaimer_note')), findsNothing);
    text = 'Now there is content.';
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(host(() async => text));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('disclaimer_note')), findsOneWidget);
  });

  group('shortenDisclaimer', () {
    test('returns null when everything fits', () {
      expect(shortenDisclaimer(shortText, 'Disclaimer:', 'Read more', 340, TextDirection.ltr), isNull);
    });
    test('is a prefix of the text that fits in two lines together with "Read more"', () {
      final s = shortenDisclaimer(longText, 'Disclaimer:', 'Read more', 300, TextDirection.ltr)!;
      expect(s.endsWith('…'), isTrue);
      expect(longText.startsWith(s.substring(0, s.length - 1)), isTrue);
      expect(s.length, lessThan(longText.length));
    });
    test('never splits an emoji', () {
      final s = shortenDisclaimer('😀' * 400, 'Disclaimer:', 'Read more', 200, TextDirection.ltr)!;
      final body = s.substring(0, s.length - 1);
      expect(body.runes.every((r) => r == 0x1F600), isTrue);
    });
  });
}
