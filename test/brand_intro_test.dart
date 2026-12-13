// OffrO brand intro video (replaces the three onboarding slides). The player is replaced by a fake so no decoder is needed;
// the real VideoPlayer wiring is covered by the source checks at the bottom.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offro_user/screens/onboarding/brand_intro_screen.dart';

class FakePlayer implements IntroPlayer {
  final ValueNotifier<IntroPlayerState> _s = ValueNotifier(const IntroPlayerState());
  final List<String> calls = [];
  Completer<void>? initGate;
  Object? initError;
  bool disposed = false;
  double? volume;
  bool? looping;
  Duration length;
  FakePlayer({this.length = const Duration(seconds: 6)});

  @override
  ValueListenable<IntroPlayerState> get state => _s;
  @override
  Future<void> initialize() async {
    calls.add('initialize');
    if (initGate != null) await initGate!.future;
    if (initError != null) throw initError!;
    _s.value = IntroPlayerState(initialized: true, duration: length, aspectRatio: 9 / 16);
  }

  @override
  Future<void> setVolume(double v) async {
    volume = v;
    calls.add('volume');
  }

  @override
  Future<void> setLooping(bool v) async {
    looping = v;
    calls.add('loop');
  }

  @override
  Future<void> play() async => calls.add('play');
  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> dispose() async {
    disposed = true;
    calls.add('dispose');
  }

  @override
  Widget buildView() => const ColoredBox(key: ValueKey('fake_video_surface'), color: Colors.green);

  void emit({Duration? position, bool error = false}) {
    final v = _s.value;
    _s.value = IntroPlayerState(
        initialized: v.initialized, hasError: error, position: position ?? v.position, duration: v.duration, aspectRatio: v.aspectRatio);
  }
}

class Harness {
  int completed = 0;
  int marked = 0;
  int playersCreated = 0;
  FakePlayer? player;
  FakePlayer Function() factory;
  bool seen;
  bool seenThrows;
  Harness({this.seen = false, this.seenThrows = false, FakePlayer Function()? make}) : factory = make ?? (() => FakePlayer());

  Widget app({Duration initTimeout = const Duration(seconds: 5), Duration grace = const Duration(seconds: 3)}) => MaterialApp(
        home: BrandIntroScreen(
          onComplete: () => completed++,
          initTimeout: initTimeout,
          playbackGrace: grace,
          alreadySeen: () async {
            if (seenThrows) throw Exception('prefs');
            return seen;
          },
          markSeen: () async => marked++,
          playerFactory: () {
            playersCreated++;
            return player = factory();
          },
        ),
      );
}

void main() {
  testWidgets('fresh install: plays automatically with its original sound (volume 1.0), once, no loop; when it ends the login flow is opened once', (t) async {
    final h = Harness();
    await t.pumpWidget(h.app());
    await t.pump();
    final p = h.player!;
    expect(h.playersCreated, 1);
    expect(p.calls, containsAllInOrder(['initialize', 'volume', 'loop', 'play']));
    expect(p.volume, 1.0);
    expect(p.looping, false);
    expect(h.completed, 0);
    p.emit(position: const Duration(seconds: 3));
    await t.pump();
    expect(h.completed, 0);                                   // still playing
    p.emit(position: const Duration(seconds: 6));              // reached the end
    await t.pump();
    await t.pump();
    expect(h.completed, 1);
    expect(h.marked, 1);                                      // completion saved with the existing preference
    expect(p.disposed, true);                                 // controller released after playback
    expect(p.calls.indexOf('pause'), lessThan(p.calls.indexOf('dispose')));
  });

  testWidgets('plays only once: finishing again (or more events) never repeats or navigates twice', (t) async {
    final h = Harness();
    await t.pumpWidget(h.app());
    await t.pump();
    final p = h.player!;
    p.emit(position: const Duration(seconds: 6));
    p.emit(position: const Duration(seconds: 6));
    await t.pump();
    await t.pump(const Duration(seconds: 30));                // even the safety timers fire nothing more
    expect(h.completed, 1);
    expect(h.marked, 1);
    expect(h.playersCreated, 1);
    expect(p.calls.where((c) => c == 'play').length, 1);
    expect(p.looping, false);
  });

  testWidgets('returning user: the intro is skipped without ever creating a player', (t) async {
    final h = Harness(seen: true);
    await t.pumpWidget(h.app());
    await t.pump();
    await t.pump();
    expect(h.playersCreated, 0);
    expect(h.completed, 1);
    expect(h.marked, 0);
  });

  testWidgets('an unreadable preference never blocks: the intro plays', (t) async {
    final h = Harness(seenThrows: true);
    await t.pumpWidget(h.app());
    await t.pump();
    expect(h.playersCreated, 1);
    expect(h.player!.calls, contains('play'));
  });

  testWidgets('video fails to initialise (missing file / codec): skips to login, no blank screen', (t) async {
    final h = Harness(make: () => FakePlayer()..initError = Exception('asset missing'));
    await t.pumpWidget(h.app());
    await t.pump();
    await t.pump();
    expect(h.completed, 1);
    expect(h.player!.disposed, true);
    expect(h.player!.calls.contains('play'), false);
  });

  testWidgets('player factory throws: skips to login', (t) async {
    final h = Harness(make: () => throw StateError('controller'));
    await t.pumpWidget(h.app());
    await t.pump();
    await t.pump();
    expect(h.completed, 1);
  });

  testWidgets('playback error while playing: skips to login', (t) async {
    final h = Harness();
    await t.pumpWidget(h.app());
    await t.pump();
    h.player!.emit(position: const Duration(seconds: 1), error: true);
    await t.pump();
    await t.pump();
    expect(h.completed, 1);
    expect(h.player!.disposed, true);
  });

  testWidgets('a player that never initialises is abandoned after the timeout', (t) async {
    final gate = Completer<void>();
    final h = Harness(make: () => FakePlayer()..initGate = gate);
    await t.pumpWidget(h.app(initTimeout: const Duration(seconds: 2)));
    await t.pump();
    expect(h.completed, 0);
    await t.pump(const Duration(seconds: 3));
    expect(h.completed, 1);
    gate.complete();                                          // a late initialisation changes nothing
    await t.pump();
    expect(h.completed, 1);
    expect(h.player!.calls.contains('play'), false);
  });

  testWidgets('a stalled video (no end event) is cut off after its length plus the grace period', (t) async {
    final h = Harness();
    await t.pumpWidget(h.app(grace: const Duration(seconds: 2)));
    await t.pump();
    await t.pump(const Duration(seconds: 7));
    expect(h.completed, 0);
    await t.pump(const Duration(seconds: 2));
    expect(h.completed, 1);
  });

  testWidgets('leaving the screen early stops and releases the player and never navigates afterwards', (t) async {
    final h = Harness();
    await t.pumpWidget(h.app());
    await t.pump();
    final p = h.player!;
    await t.pumpWidget(const MaterialApp(home: SizedBox()));   // the screen is removed (e.g. replaced by another route)
    expect(p.calls, containsAll(['pause', 'dispose']));
    p.emit(position: const Duration(seconds: 6));
    await t.pump(const Duration(seconds: 30));
    expect(h.completed, 0);
    expect(h.marked, 0);
  });

  testWidgets('layout: warm background, original 9:16 ratio kept on any screen size, no controls', (t) async {
    for (final size in const [Size(360, 640), Size(411, 914), Size(320, 480), Size(800, 1280), Size(1080, 1920)]) {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      final h = Harness();
      await t.pumpWidget(h.app());
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      final box = t.getSize(find.byKey(const ValueKey('brand_intro_video')));
      expect((box.width / box.height - 9 / 16).abs() < 0.01, true, reason: '$size -> $box');
      expect(box.width <= size.width + 0.5 && box.height <= size.height + 0.5, true, reason: '$size');
      expect(find.byKey(const ValueKey('fake_video_surface')), findsOneWidget);
      expect(find.byType(IconButton), findsNothing);
      expect(find.byType(Slider), findsNothing);
      expect(find.byType(TextButton), findsNothing);
      expect(t.widget<Scaffold>(find.byType(Scaffold)).backgroundColor, const Color(0xFFF3EBDD));
    }
    t.view.resetPhysicalSize();
    t.view.resetDevicePixelRatio();
  });

  group('wiring', () {
    String src(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');
    String noComments(String t) => t.replaceAll(RegExp(r'//.*'), '');

    test('the real player plays the bundled asset with sound, once, without controls', () {
      final s = noComments(src('lib/screens/onboarding/brand_intro_screen.dart'));
      expect(s, contains('assets/videos/offro_brand_intro.mp4'));
      expect(RegExp(r'VideoPlayerController\.asset\(').hasMatch(s), isTrue);
      expect(RegExp(r'setVolume\(\s*1(\.0)?\s*\)').hasMatch(s), isTrue);
      expect(RegExp(r'setVolume\(\s*0(\.0)?\s*\)').hasMatch(s), isFalse);
      expect(RegExp(r'setLooping\(\s*false\s*\)').hasMatch(s), isTrue);
      expect(RegExp(r'setLooping\(\s*true\s*\)').hasMatch(s), isFalse);
      expect(s.contains('VideoProgressIndicator'), isFalse);
      expect(s.contains('ChewieController'), isFalse);
      expect(s, contains('VideoPlayer('));
      expect(s, contains('dispose()'));
      expect(s, contains('onboarding_done')); // the existing first-install completion preference
    });

    test('main opens the intro (not the old slides) and sends completion to login', () {
      final m = noComments(src('lib/main.dart'));
      final fn = RegExp(r'static void goOnboarding\(\)\s*\{(.*?)\n  \}', dotAll: true).firstMatch(m);
      expect(fn, isNotNull);
      final body = fn!.group(1)!;
      expect(RegExp(r'BrandIntroScreen\(\s*onComplete:\s*goLogin\s*,?\s*\)').hasMatch(body), isTrue);
      expect(body.contains('OnboardingScreen('), isFalse);
    });

    test('first install only: the splash restores a saved session / guest first and shows the intro only when onboarding is not done', () {
      final sp = noComments(src('lib/screens/splash/splash_screen.dart'));
      final user = sp.indexOf('widget.onUser?.call(');
      final flag = sp.indexOf('onboarding_done');
      final intro = sp.indexOf('widget.onOnboarding?.call()');
      final login = sp.indexOf('widget.onLogin?.call()');
      expect(user, greaterThan(-1));
      expect(flag, greaterThan(user));       // the saved session is restored before the flag is even read
      expect(intro, greaterThan(flag));
      expect(login, greaterThan(-1));
    });

    test('pubspec bundles assets/videos/ and the approved MP4 exists', () {
      final y = src('pubspec.yaml');
      final assets = RegExp(r'^  assets:\n((?:    - .*\n?)+)', multiLine: true).firstMatch(y);
      expect(assets, isNotNull);
      final entries = assets!.group(1)!.split('\n').map((l) => l.trim().replaceFirst('- ', '')).where((l) => l.isNotEmpty).toList();
      expect(entries, contains('assets/videos/'));
      expect(File('assets/videos/offro_brand_intro.mp4').existsSync(), isTrue);
      expect(File('assets/videos/offro_brand_intro.mp4').lengthSync(), greaterThan(0));
    });

    test('the old slide screen is kept and no new dependency was needed for the video', () {
      expect(File('lib/screens/onboarding/onboarding_screen.dart').existsSync(), isTrue);
      expect(src('pubspec.yaml'), contains('video_player:'));
    });
  });
}
