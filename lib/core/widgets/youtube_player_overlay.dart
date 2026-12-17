// Dedicated full-screen YouTube player for Home hero videos.
//
// Why not inline: the Home hero is ~1.08:1 (320 x 296 dp on a typical phone). A 16:9 video can fill its width (180 dp high) but then leaves
// ~40 % of the hero as empty black bars; filling the height would crop or stretch the video. So the hero keeps its thumbnail and the video
// opens here, where the player gets the whole screen in its own 16:9 shape.
//
// The official YouTube player (its own controls and branding) is used unchanged. Closing the page (X or Android back) disposes the player and
// returns to the Home screen exactly as it was: the page is pushed on top of Home, which is neither rebuilt nor reloaded.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../constants/app_constants.dart' show kPrimary;
import '../l10n/l10n.dart';
import '../youtube/youtube_hero_logic.dart';

/// Opens the full-screen player and completes when it is closed. Never throws; a null/back result counts as [YoutubeOverlayResult.closed].
Future<YoutubeOverlayResult> showYoutubePlayerOverlay(BuildContext context, {required String videoId}) async {
  final r = await Navigator.of(context, rootNavigator: true).push<YoutubeOverlayResult>(
    PageRouteBuilder<YoutubeOverlayResult>(
      opaque: true,
      fullscreenDialog: true,
      pageBuilder: (_, __, ___) => YoutubeFullscreenPlayer(videoId: videoId),
      transitionsBuilder: (_, animation, __, child) => FadeTransition(opacity: animation, child: child),
    ),
  );
  return r ?? YoutubeOverlayResult.closed;
}

class YoutubeFullscreenPlayer extends StatefulWidget {
  final String videoId;
  const YoutubeFullscreenPlayer({super.key, required this.videoId});

  @override
  State<YoutubeFullscreenPlayer> createState() => _YoutubeFullscreenPlayerState();
}

class _YoutubeFullscreenPlayerState extends State<YoutubeFullscreenPlayer> with WidgetsBindingObserver {
  late final YoutubePlayerController _controller;
  StreamSubscription<dynamic>? _sub;
  bool _ended = false;
  bool _done = false; // pop only once
  String _lastState = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = YoutubePlayerController.fromVideoId(
      videoId: widget.videoId,
      autoPlay: true,
      params: const YoutubePlayerParams(
        origin: kYoutubePlayerOrigin, // 5.2.x: page base URL + iframe host + player origin in one value
        showControls: true, // the official controls stay visible
        showFullscreenButton: false, // this page already is the full-screen player
        strictRelatedVideos: true,
        playsInline: true,
      ),
    );
    _sub = _controller.listen(_onValue);
    // The page measures the iframe once when it is created; make it follow the WebView box (see kYoutubeFitScript).
    for (final ms in const [400, 1200, 2500]) {
      Timer(Duration(milliseconds: ms), _fit);
    }
  }

  void _fit() {
    if (!mounted) return;
    unawaited(_controller.webViewController.runJavaScript(kYoutubeFitScript).catchError((_) {}));
  }

  void _onValue(dynamic value) {
    if (!mounted || _done) return;
    final state = '${value.playerState}';
    if (state != _lastState) {
      _lastState = state;
      _fit();
    }
    if (value.hasError) {
      _finish(YoutubeOverlayResult.failed); // Home shows the friendly OffrO fallback (+ Watch on YouTube)
    } else if (value.playerState == PlayerState.ended) {
      if (!_ended) setState(() => _ended = true); // stay open: Replay + Close
    } else if (_ended && value.playerState == PlayerState.playing) {
      setState(() => _ended = false);
    }
  }

  void _finish(YoutubeOverlayResult r) {
    if (_done) return;
    _done = true;
    if (mounted) Navigator.of(context).pop(r);
  }

  void _close() => _finish(_ended ? YoutubeOverlayResult.ended : YoutubeOverlayResult.closed);

  void _replay() {
    setState(() => _ended = false);
    unawaited(_controller.loadVideoById(videoId: widget.videoId).catchError((_) {}));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(_controller.pauseVideo().catchError((_) {})); // no sound in the background
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    unawaited(_controller.close().catchError((_) {}));
    super.dispose();
  }

  Widget _closeButton(BuildContext context) => PositionedDirectional(
        top: 8,
        end: 8,
        child: Semantics(
          button: true,
          label: context.l10n.heroVideoClose,
          child: Tooltip(
            message: context.l10n.heroVideoClose,
            child: Material(
              color: const Color(0x99000000),
              shape: const CircleBorder(side: BorderSide(color: Color(0x33FFFFFF))),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _close,
                child: const SizedBox(width: 48, height: 48, child: Icon(Icons.close_rounded, color: Colors.white, size: 26)),
              ),
            ),
          ),
        ),
      );

  Widget _endedPanel(BuildContext context) => Positioned.fill(
        child: ColoredBox(
          color: const Color(0xCC000000),
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Image.asset('assets/logo_white.png', height: 28, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: _replay,
                icon: const Icon(Icons.replay_rounded, size: 22),
                label: Text(context.l10n.heroVideoReplay),
                style: ElevatedButton.styleFrom(
                    backgroundColor: kPrimary,
                    foregroundColor: Colors.white,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14)),
              ),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    // PopScope: the Android back button closes this page like the X (and the player is disposed in dispose()).
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(fit: StackFit.expand, children: [
            // the player takes the largest 16:9 box that fits the screen (portrait: full width; landscape: full height)
            Center(child: YoutubePlayer(controller: _controller, aspectRatio: kYoutubeAspectRatio)),
            if (_ended) _endedPanel(context),
            _closeButton(context),
          ]),
        ),
      ),
    );
  }
}
