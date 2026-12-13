// lib/screens/onboarding/brand_intro_screen.dart
// OFFRO — brand intro video. Replaces the three onboarding slides: plays assets/videos/offro_brand_intro.mp4 once (with its original sound, no controls,
// no loop, original 9:16 ratio) after a fresh install, then continues to the normal login flow. Any problem (missing file, initialise
// error, playback error, a hung player) skips the intro instead of leaving the user on a blank screen.
//
// Session / guest restoration is NOT done here: the splash screen decides whether to show this at all (it only does so for a user with
// no saved session and no completed intro). The completion flag is the existing `onboarding_done` preference.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

import '../../core/design/offro_tokens.dart' show OffroColors;

/// The approved video asset. Keep the file separate: it can be replaced (e.g. by a higher-resolution version) without code changes.
const String kBrandIntroAsset = 'assets/videos/offro_brand_intro.mp4';

/// Existing "intro / onboarding finished" preference (the same key the old slides used).
const String kOnboardingDoneKey = 'onboarding_done';

/// What the screen needs from a video player (a thin seam so the behaviour can be tested without a real decoder).
class IntroPlayerState {
  final bool initialized;
  final bool hasError;
  final Duration position;
  final Duration duration;
  final double aspectRatio;
  const IntroPlayerState({
    this.initialized = false,
    this.hasError = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.aspectRatio = 9 / 16,
  });
}

abstract class IntroPlayer {
  ValueListenable<IntroPlayerState> get state;
  Future<void> initialize();
  Future<void> setVolume(double v);
  Future<void> setLooping(bool v);
  Future<void> play();
  Future<void> pause();
  Future<void> dispose();
  Widget buildView();
}

/// The real player: video_player on the bundled asset.
class VideoIntroPlayer implements IntroPlayer {
  final VideoPlayerController _c = VideoPlayerController.asset(kBrandIntroAsset, videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
  final ValueNotifier<IntroPlayerState> _s = ValueNotifier(const IntroPlayerState());
  bool _disposed = false;

  VideoIntroPlayer() {
    _c.addListener(_sync);
  }

  void _sync() {
    if (_disposed) return;
    final v = _c.value;
    _s.value = IntroPlayerState(
      initialized: v.isInitialized,
      hasError: v.hasError,
      position: v.position,
      duration: v.duration,
      aspectRatio: v.isInitialized && v.aspectRatio > 0 ? v.aspectRatio : 9 / 16,
    );
  }

  @override
  ValueListenable<IntroPlayerState> get state => _s;
  @override
  Future<void> initialize() async {
    await _c.initialize();
    _sync();
  }

  @override
  Future<void> setVolume(double v) => _c.setVolume(v);
  @override
  Future<void> setLooping(bool v) => _c.setLooping(v);
  @override
  Future<void> play() => _c.play();
  @override
  Future<void> pause() => _c.pause();
  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _c.removeListener(_sync);
    await _c.dispose();     // (the state notifier has no other resources; it is left to the garbage collector so a listener still attached never trips)
  }

  @override
  Widget buildView() => VideoPlayer(_c);     // no controls: VideoPlayer is the bare video surface
}

class BrandIntroScreen extends StatefulWidget {
  /// Called exactly once when the intro is over (finished, skipped or failed). The app wires this to the login screen.
  final VoidCallback onComplete;
  final IntroPlayer Function()? playerFactory;
  /// True if the intro was already shown on this install. Default: the `onboarding_done` preference.
  final Future<bool> Function()? alreadySeen;
  final Future<void> Function()? markSeen;
  /// How long the player may take to initialise, and how long past the video's length playback may take, before the intro is skipped.
  final Duration initTimeout;
  final Duration playbackGrace;

  const BrandIntroScreen({
    super.key,
    required this.onComplete,
    this.playerFactory,
    this.alreadySeen,
    this.markSeen,
    this.initTimeout = const Duration(seconds: 5),
    this.playbackGrace = const Duration(seconds: 3),
  });

  @override
  State<BrandIntroScreen> createState() => _BrandIntroScreenState();
}

class _BrandIntroScreenState extends State<BrandIntroScreen> {
  IntroPlayer? _player;
  Timer? _watchdog;
  bool _finished = false;      // one-shot guard: completion / navigation happens once
  bool _shown = false;         // the first frame is ready: fade the video in

  Future<bool> _seen() => (widget.alreadySeen ?? _defaultSeen)();
  Future<void> _mark() => (widget.markSeen ?? _defaultMark)();

  static Future<bool> _defaultSeen() async => (await SharedPreferences.getInstance()).getBool(kOnboardingDoneKey) ?? false;
  static Future<void> _defaultMark() async => (await SharedPreferences.getInstance()).setBool(kOnboardingDoneKey, true);

  @override
  void initState() {
    super.initState();
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
    ));
    _start();
  }

  Future<void> _start() async {
    try {
      if (await _seen()) {                       // returning user: straight on to the normal entry flow
        await _finish(markDone: false);
        return;
      }
    } catch (_) {
      // an unreadable preference must not block the app: fall through and show the intro
    }
    if (!mounted || _finished) return;
    IntroPlayer? p;
    try {
      p = (widget.playerFactory ?? VideoIntroPlayer.new)();
      _player = p;
      p.state.addListener(_onPlayerState);
      _watchdog = Timer(widget.initTimeout, () => _finish());                 // a player that never initialises
      await p.initialize();
      if (!mounted || _finished) return;
      await p.setVolume(1.0);                      // the video's original audio, as supplied
      await p.setLooping(false);
      final d = p.state.value.duration;
      _watchdog?.cancel();
      _watchdog = Timer((d > Duration.zero ? d : const Duration(seconds: 10)) + widget.playbackGrace, () => _finish());
      if (mounted) setState(() => _shown = true);
      await p.play();
      _onPlayerState();                                                       // already finished / failed by now?
    } catch (_) {
      await _finish();                                                        // missing file, codec problem, controller failure
    }
  }

  void _onPlayerState() {
    if (_finished) return;
    final v = _player?.state.value;
    if (v == null) return;
    if (v.hasError) {
      _finish();
      return;
    }
    if (v.initialized && v.duration > Duration.zero && v.position >= v.duration) _finish();
  }

  /// Ends the intro exactly once: stops and releases the player, remembers that it was shown, then continues.
  Future<void> _finish({bool markDone = true}) async {
    if (_finished) return;
    _finished = true;
    _watchdog?.cancel();
    final p = _player;
    _player = null;
    if (p != null) {
      p.state.removeListener(_onPlayerState);
      try { await p.pause(); } catch (_) {}
      try { await p.dispose(); } catch (_) {}
    }
    if (markDone) {
      try { await _mark(); } catch (_) {}
    }
    if (mounted) widget.onComplete();
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    if (!_finished) {                           // left the screen by any other route: nothing keeps playing in the background
      _finished = true;
      final p = _player;
      _player = null;
      if (p != null) {
        p.state.removeListener(_onPlayerState);
        p.pause().catchError((_) {});
        p.dispose().catchError((_) {});
      }
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = _player;
    return Scaffold(
      backgroundColor: OffroColors.background,         // warm off-white, same as the app; the video's own background matches it
      body: SizedBox.expand(
        child: p == null
            ? const SizedBox.shrink()
            : AnimatedOpacity(
                opacity: _shown ? 1 : 0,
                duration: const Duration(milliseconds: 250),
                child: Center(
                  child: ValueListenableBuilder<IntroPlayerState>(
                    valueListenable: p.state,
                    builder: (_, s, __) => AspectRatio(      // keeps the original ratio: scaled to fit, never stretched
                      key: const ValueKey('brand_intro_video'),
                      aspectRatio: s.aspectRatio,
                      child: p.buildView(),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
