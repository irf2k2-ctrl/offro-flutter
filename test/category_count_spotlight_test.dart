// Home categories: the store count is no longer a permanent red badge. Every few seconds ONE random category swaps its icon for its
// count (white number in a dark-brown circle) for ~2 s. These tests drive the real controller, host and tile widgets with fake time.
// No network, no real storage.
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:offro_user/core/utils/category_count_spotlight.dart';
import 'package:offro_user/screens/home/widgets/category_count_spotlight_host.dart';
import 'package:offro_user/screens/home/widgets/category_tile_icon.dart';

const circleKey = ValueKey('category_count_circle');
final circles = find.byKey(circleKey);
const _step = Duration(milliseconds: 100);

const _bgs = [Color(0xFFE7D7C8), Color(0xFFD9E8DD), Color(0xFFE8DDF0), Color(0xFFF3E1D3), Color(0xFFDCE6F2), Color(0xFFF0E6C9), Color(0xFFE2EFEA), Color(0xFFF1DADA)];

/// A row of tiles built exactly like the Home grid does: host -> ListenableBuilder -> CategoryTileIcon.
Widget grid(List<int> counts, {bool active = true, CategoryCountSpotlight? spotlight, Widget? child}) => MaterialApp(
      home: Scaffold(
        body: CategorySpotlightHost(
          active: active,
          tileCount: counts.length,
          spotlight: spotlight,
          builder: (context, s) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (var i = 0; i < counts.length; i++)
                ListenableBuilder(
                  listenable: s,
                  builder: (_, __) => CategoryTileIcon(
                    key: ValueKey('tile$i'),
                    background: _bgs[i % _bgs.length],
                    count: counts[i],
                    showCount: s.active == i,
                    icon: Icon(Icons.store, key: ValueKey('icon$i')),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );

Future<void> run(WidgetTester t, Duration total, [void Function()? each]) async {
  for (var e = Duration.zero; e < total; e += _step) {
    await t.pump(_step);
    each?.call();
  }
}

Future<void> unmount(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('timing', () {
    testWidgets('1. all icons at first; nothing for 5 seconds; then one count appears', (t) async {
      final sp = CategoryCountSpotlight(random: Random(1));
      await t.pumpWidget(grid([3, 0, 5, 2], spotlight: sp));
      expect(circles, findsNothing);
      for (var i = 0; i < 4; i++) {
        expect(find.byKey(ValueKey('icon$i')), findsOneWidget);
      }
      await run(t, const Duration(milliseconds: 4900));
      expect(circles, findsNothing);
      expect(sp.active, isNull);
      await run(t, const Duration(milliseconds: 400)); // 5.3 s
      expect(sp.active, isNotNull);
      await t.pump(const Duration(milliseconds: 300));
      expect(circles, findsOneWidget);
      await unmount(t);
    });

    testWidgets('~2 s on screen, then the original icon returns; the next one comes after a 3-5 s pause', (t) async {
      final sp = CategoryCountSpotlight(random: Random(3));
      await t.pumpWidget(grid([3, 0, 5, 2], spotlight: sp));
      await run(t, const Duration(seconds: 5, milliseconds: 200));
      final shownIdx = sp.active!;
      // The count shows from t = 5.0 s. AnimatedSwitcher keeps the outgoing icon in the tree for its 250 ms cross-fade, so let the
      // fade finish (0.4 s) before asserting that the icon is really gone; the count is still within its 2 s (until t = 7.0 s).
      await t.pump(const Duration(milliseconds: 400)); // t = 5.6 s
      expect(sp.active, shownIdx);
      expect(find.byKey(ValueKey('icon$shownIdx')), findsNothing, reason: 'the icon is replaced by the count while it shows');
      expect(circles, findsOneWidget);
      await run(t, const Duration(milliseconds: 1000)); // t = 6.6 s, still showing
      expect(sp.active, shownIdx);
      await run(t, const Duration(milliseconds: 700)); // t = 7.3 s, past the 2 s
      expect(sp.active, isNull);
      await t.pump(const Duration(milliseconds: 400)); // cross-fade done
      expect(circles, findsNothing);
      expect(find.byKey(ValueKey('icon$shownIdx')), findsOneWidget, reason: 'the original category icon is back');
      await unmount(t);
    });

    testWidgets('over two minutes: each count shows ~2 s and the pause between them is 3-5 s', (t) async {
      final sp = CategoryCountSpotlight(random: Random(11));
      await t.pumpWidget(grid([3, 0, 5, 2, 9, 1, 0, 4], spotlight: sp));
      final timeline = <bool>[];
      await run(t, const Duration(seconds: 120), () => timeline.add(sp.active != null));
      // runs of "showing" / "not showing", in 100 ms samples
      final runs = <MapEntry<bool, int>>[];
      for (final v in timeline) {
        if (runs.isNotEmpty && runs.last.key == v) {
          runs[runs.length - 1] = MapEntry(v, runs.last.value + 1);
        } else {
          runs.add(MapEntry(v, 1));
        }
      }
      expect(runs.first.key, isFalse);
      expect(runs.first.value, inInclusiveRange(49, 51), reason: 'first count after the 5 s start delay');
      var shows = 0;
      for (var i = 1; i < runs.length - 1; i++) {
        final r = runs[i];
        if (r.key) {
          shows++;
          expect(r.value, inInclusiveRange(19, 21), reason: 'shown for about 2 s');
        } else {
          expect(r.value, inInclusiveRange(28, 52), reason: 'a 3-5 s pause');
        }
      }
      expect(shows, greaterThan(10));
      await unmount(t);
    });
  });

  group('who shows', () {
    testWidgets('2. never more than one count at the same time', (t) async {
      final sp = CategoryCountSpotlight(random: Random(5));
      await t.pumpWidget(grid([3, 0, 5, 2, 9, 1, 0, 4], spotlight: sp));
      var maxShown = 0;
      await run(t, const Duration(seconds: 180), () {
        maxShown = max(maxShown, circles.evaluate().length);
      });
      expect(maxShown, 1);
      await unmount(t);
    });

    testWidgets('3. zero-store categories animate and show the number 0; 4. positive counts show theirs', (t) async {
      final counts = [0, 7, 0, 12, 3, 0, 1, 25];
      final sp = CategoryCountSpotlight(random: Random(9));
      await t.pumpWidget(grid(counts, spotlight: sp));
      final seen = <int>{};
      final texts = <String>{};
      await run(t, const Duration(seconds: 600), () {
        final a = sp.active;
        if (a != null) {
          seen.add(a);
          for (final w in circles.evaluate()) {
            final tx = find.descendant(of: find.byWidget(w.widget), matching: find.byType(Text)).evaluate();
            for (final e in tx) {
              texts.add((e.widget as Text).data!);
            }
          }
        }
      });
      expect(seen, {0, 1, 2, 3, 4, 5, 6, 7}, reason: 'every category is eligible, zero-store ones included');
      expect(texts, containsAll(['0', '7', '12', '3', '1', '25']));
      await unmount(t);
    });

    testWidgets('6. when EVERY category has zero stores the animation keeps going', (t) async {
      final sp = CategoryCountSpotlight(random: Random(2));
      await t.pumpWidget(grid([0, 0, 0, 0, 0, 0, 0, 0], spotlight: sp));
      var shows = 0;
      bool? was;
      await run(t, const Duration(seconds: 120), () {
        final now = sp.active != null;
        if (now && was != true) shows++;
        was = now;
      });
      expect(shows, greaterThan(10));
      await run(t, const Duration(seconds: 6));
      expect(find.text('0'), findsNWidgets(circles.evaluate().length));
      await unmount(t);
    });

    testWidgets('a single category animates repeatedly', (t) async {
      final sp = CategoryCountSpotlight(random: Random(4));
      await t.pumpWidget(grid([6], spotlight: sp));
      final seq = <int>[];
      int? last;
      await run(t, const Duration(seconds: 90), () {
        final a = sp.active;
        if (a != null && a != last) seq.add(a);
        last = a;
      });
      expect(seq.length, greaterThan(5));
      expect(seq.toSet(), {0});
      await unmount(t);
    });

    testWidgets('5. the choice is random: no fixed order, never the same tile twice in a row, and it differs between runs', (t) async {
      Future<List<int>> sequence(int seed) async {
        final sp = CategoryCountSpotlight(random: Random(seed));
        await t.pumpWidget(grid([1, 2, 3, 4, 5, 6, 7, 8], spotlight: sp));
        final seq = <int>[];
        int? last;
        await run(t, const Duration(seconds: 300), () {
          final a = sp.active;
          if (a != null && a != last) seq.add(a);
          last = a;
        });
        await unmount(t);
        return seq;
      }

      final a = await sequence(21);
      final b = await sequence(22);
      expect(a.length, greaterThan(30));
      for (var i = 1; i < a.length; i++) {
        expect(a[i], isNot(a[i - 1]), reason: 'no immediate repeat');
      }
      expect(a.take(16).toList(), isNot(List.generate(16, (i) => i % 8)), reason: 'not 0,1,2,...');
      expect(a.take(16).toList(), isNot(List.generate(16, (i) => 7 - i % 8)));
      expect(a.take(20).toList(), isNot(b.take(20).toList()), reason: 'different runs, different order');
      expect(a.toSet().length, 8);
    });

    test('a fresh controller shows nothing and holds no timer until it is started', () {
      final c = CategoryCountSpotlight(random: Random(1));
      c.setTileCount(1);
      expect(c.active, isNull);
      expect(c.hasPendingTimer, isFalse);
      c.dispose();
    });
  });

  group('data and appearance', () {
    testWidgets('the shown number is the latest count from the data, never a stored copy', (t) async {
      final sp = CategoryCountSpotlight(random: Random(8));
      await t.pumpWidget(grid([2, 3], spotlight: sp));
      String? shown() {
        final c = circles.evaluate();
        if (c.isEmpty) return null;
        return (find.descendant(of: circles, matching: find.byType(Text)).evaluate().single.widget as Text).data;
      }

      var seen = <String>{};
      await run(t, const Duration(seconds: 120), () => seen.add(shown() ?? ''));
      expect(seen..remove(''), {'2', '3'});
      // new data arrives (a refresh): same host, new counts
      await t.pumpWidget(grid([40, 120], spotlight: sp));
      seen = <String>{};
      await run(t, const Duration(seconds: 120), () => seen.add(shown() ?? ''));
      expect(seen..remove(''), {'40', '99+'});
      await unmount(t);
    });

    testWidgets('circle: dark brown, white bold number, centred; tile size and background colour never change', (t) async {
      final sp = CategoryCountSpotlight(random: Random(6));
      await t.pumpWidget(grid([3, 0], spotlight: sp));
      BoxDecoration outer(int i) =>
          t.widget<Container>(find.descendant(of: find.byKey(ValueKey('tile$i')), matching: find.byType(Container)).first).decoration as BoxDecoration;
      final before = [for (var i = 0; i < 2; i++) t.getSize(find.byKey(ValueKey('tile$i')))];
      expect(before, everyElement(const Size(56, 56)));
      await run(t, const Duration(seconds: 5, milliseconds: 600));
      final idx = sp.active!;
      expect([for (var i = 0; i < 2; i++) t.getSize(find.byKey(ValueKey('tile$i')))], before, reason: 'layout does not move');
      expect(outer(idx).color, _bgs[idx], reason: 'the category background colour is untouched');
      final circle = t.widget<Container>(circles);
      expect((circle.decoration as BoxDecoration).color, const Color(0xFF4A2C1D));
      expect((circle.decoration as BoxDecoration).shape, BoxShape.circle);
      final number = find.descendant(of: circles, matching: find.byType(Text));
      final style = t.widget<Text>(number).style!;
      expect(style.color, Colors.white);
      expect(style.fontWeight, FontWeight.w800);
      expect(t.getCenter(number).dx, closeTo(t.getCenter(find.byKey(ValueKey('tile$idx'))).dx, 1));
      expect(t.getCenter(number).dy, closeTo(t.getCenter(find.byKey(ValueKey('tile$idx'))).dy, 1));
      expect(t.getSize(circles).width, lessThan(56));
      await unmount(t);
    });

    test('the Home grid uses the new tile and no red pill any more (source check)', () {
      final src = File('lib/main.dart').readAsStringSync();
      final row = src.substring(src.indexOf('class _CategoryChipsRowState'), src.indexOf('// 6. Discover Products'));
      expect(row, contains('CategoryTileIcon('));
      expect(row, contains('CategorySpotlightHost('));
      expect(row, isNot(contains('_countPillRed')));
      expect(row, isNot(contains('0xFFD32F2F')));
      expect(row, contains('onTap: () => Navigator.push('), reason: 'tap navigation is unchanged');
      expect(row, contains('allCategoryCounts('), reason: 'the existing count calculation is still the source');
      expect(src, contains('active: _navIdx == 0'));
    });
  });

  group('lifecycle', () {
    testWidgets('7a. leaving the Home tab stops it at once; returning waits 5 s again; one timer at a time', (t) async {
      final sp = CategoryCountSpotlight(random: Random(13));
      await t.pumpWidget(grid([3, 0, 5], spotlight: sp));
      await run(t, const Duration(seconds: 6));
      expect(sp.active, isNotNull);
      await t.pumpWidget(grid([3, 0, 5], active: false, spotlight: sp)); // another tab selected
      expect(sp.isRunning, isFalse);
      expect(sp.active, isNull);
      expect(sp.hasPendingTimer, isFalse);
      await t.pump(const Duration(milliseconds: 400));
      expect(circles, findsNothing);
      await run(t, const Duration(seconds: 60));
      expect(sp.active, isNull, reason: 'nothing runs while Home is not shown');
      // back on Home: toggle quickly many times - still a single timer, fresh 5 s wait
      for (var i = 0; i < 5; i++) {
        await t.pumpWidget(grid([3, 0, 5], active: i.isEven, spotlight: sp));
        await t.pumpWidget(grid([3, 0, 5], active: true, spotlight: sp));
      }
      expect(sp.isRunning, isTrue);
      await run(t, const Duration(milliseconds: 4800));
      expect(sp.active, isNull);
      await run(t, const Duration(milliseconds: 600));
      expect(sp.active, isNotNull);
      var maxShown = 0;
      await run(t, const Duration(seconds: 120), () => maxShown = max(maxShown, circles.evaluate().length));
      expect(maxShown, lessThanOrEqualTo(1));
      await unmount(t);
    });

    testWidgets('7b. another screen on top of Home pauses it; coming back resumes it', (t) async {
      final nav = GlobalKey<NavigatorState>();
      final sp = CategoryCountSpotlight(random: Random(14));
      await t.pumpWidget(MaterialApp(
        navigatorKey: nav,
        home: Scaffold(
          body: CategorySpotlightHost(
            active: true,
            tileCount: 3,
            spotlight: sp,
            builder: (_, s) => ListenableBuilder(
              listenable: s,
              builder: (_, __) => CategoryTileIcon(background: Colors.brown, count: 4, showCount: s.active == 0, icon: const Icon(Icons.store)),
            ),
          ),
        ),
      ));
      await run(t, const Duration(seconds: 6));
      expect(sp.isRunning, isTrue);
      nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('category stores'))));
      await t.pumpAndSettle();
      expect(sp.isRunning, isFalse, reason: 'Home is covered by another screen');
      expect(sp.hasPendingTimer, isFalse);
      nav.currentState!.pop();
      await t.pumpAndSettle();
      expect(sp.isRunning, isTrue);
      expect(sp.active, isNull, reason: 'starts afresh');
      await unmount(t);
      expect(sp.hasPendingTimer, isFalse);
    });

    testWidgets('app in the background pauses it; resumed restarts it', (t) async {
      final sp = CategoryCountSpotlight(random: Random(15));
      await t.pumpWidget(grid([3, 0, 5], spotlight: sp));
      await run(t, const Duration(seconds: 6));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump();
      expect(sp.isRunning, isFalse);
      expect(sp.active, isNull);
      expect(sp.hasPendingTimer, isFalse);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(sp.isRunning, isTrue);
      await unmount(t);
    });

    testWidgets('7c. leaving Home for good (dispose) cancels the timer: nothing left running', (t) async {
      final sp = CategoryCountSpotlight(random: Random(16));
      await t.pumpWidget(grid([3, 0, 5], spotlight: sp));
      await run(t, const Duration(seconds: 6));
      expect(sp.hasPendingTimer, isTrue);
      await t.pumpWidget(const SizedBox());
      expect(sp.hasPendingTimer, isFalse);
      expect(sp.isRunning, isFalse);
      await t.pump(const Duration(minutes: 5)); // would throw "setState after dispose" / leave a pending timer if anything survived
      expect(t.takeException(), isNull);
    });

    test('start() twice does not stack timers; stop() is safe to repeat', () {
      final c = CategoryCountSpotlight(random: Random(1));
      c.setTileCount(3);
      c.start();
      c.start();
      expect(c.hasPendingTimer, isTrue);
      c.stop();
      c.stop();
      expect(c.hasPendingTimer, isFalse);
      c.dispose();
    });
  });
}
