// A YouTube video slide for the Home hero (admin-added videos in Default Merchant Banner).
//
// Thumbnail first; the official YouTube embedded player (with its own controls and branding - never hidden) is created ONLY when the
// customer taps play. At most one player exists at a time. The player is closed when: the slide is replaced, the app goes to the
// background, another screen is opened over Home, the hero scrolls mostly out of view, the video ends, or playback fails.
import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../constants/app_constants.dart' show routeObserver;
import '../l10n/l10n.dart';
import '../youtube/youtube_hero_logic.dart';

class YoutubeHeroSlide extends StatefulWidget {
  final Map<String, dynamic> slide;
  final VoidCallback? onPlayStarted; // Home stops its timed slide rotation
  final VoidCallback onEnded; // finished or failed -> Home shows the next slide

  const YoutubeHeroSlide({super.key, required this.slide, this.onPlayStarted, required this.onEnded});

  /// True while a YouTube hero video is playing (Home hides its text overlay so it never covers the player's controls).
  static final ValueNotifier<bool> playing = ValueNotifier<bool>(false);

  @override
  State<YoutubeHeroSlide> createState() => _YoutubeHeroSlideState();
}

class _YoutubeHeroSlideState extends State<YoutubeHeroSlide> with WidgetsBindingObserver, RouteAware {
  static _YoutubeHeroSlideState? _active; // only one video plays at a time

  YoutubePlayerController? _controller;
  StreamSubscription<dynamic>? _sub;
  ScrollPosition? _scroll;
  PageRoute<dynamic>? _route;
  Timer? _failTimer;
  bool _failed = false;

  String get _id => cleanVideoId(widget.slide['video_id']);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute && route != _route) {
      if (_route != null) routeObserver.unsubscribe(this);
      _route = route;
      routeObserver.subscribe(this, route);
    }
    final pos = Scrollable.maybeOf(context)?.position;
    if (pos != _scroll) {
      _scroll?.removeListener(_onScroll);
      _scroll = pos;
      _scroll?.addListener(_onScroll);
    }
  }

  // another screen opened over Home
  @override
  void didPushNext() => _stop();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _stop(); // no sound / playback in the background
  }

  void _onScroll() {
    if (_controller == null || !mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached) return;
    final f = visibleFraction(
        top: box.localToGlobal(Offset.zero).dy, height: box.size.height, viewportHeight: MediaQuery.of(context).size.height);
    if (f < kHeroMinVisibleFraction) _stop();
  }

  void _start() {
    if (_controller != null || _failed || _id.isEmpty) return;
    final other = _active;
    if (other != null && other != this) other._stop(); // one video at a time
    _active = this;
    final c = YoutubePlayerController.fromVideoId(
      videoId: _id,
      autoPlay: true,
      params: const YoutubePlayerParams(
        showControls: true, // the official controls stay visible
        showFullscreenButton: true,
        strictRelatedVideos: true,
        playsInline: true,
      ),
    );
    _sub = c.listen((value) {
      if (!mounted) return;
      if (value.hasError) {
        _fail();
      } else if (value.playerState == PlayerState.ended) {
        _stop();
        widget.onEnded();
      }
    });
    setState(() => _controller = c);
    YoutubeHeroSlide.playing.value = true;
    widget.onPlayStarted?.call();
  }

  void _fail() {
    _stop();
    if (!mounted) return;
    setState(() => _failed = true);
    _failTimer?.cancel();
    _failTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) widget.onEnded(); // friendly message first, then the next slide
    });
  }

  /// Closes the player (idempotent).
  void _stop() {
    final c = _controller;
    _sub?.cancel();
    _sub = null;
    _controller = null;
    if (_active == this) {
      _active = null;
      YoutubeHeroSlide.playing.value = false;
    }
    if (c != null) {
      unawaited(c.close().catchError((_) {}));
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    routeObserver.unsubscribe(this);
    _scroll?.removeListener(_onScroll);
    _failTimer?.cancel();
    final c = _controller;
    _sub?.cancel();
    _controller = null;
    if (_active == this) {
      _active = null;
      // not during the framework's teardown: listeners may call setState
      WidgetsBinding.instance.addPostFrameCallback((_) => YoutubeHeroSlide.playing.value = false);
    }
    if (c != null) unawaited(c.close().catchError((_) {}));
    super.dispose();
  }

  Widget _thumbnail() {
    final fallback = (widget.slide['image_url'] ?? '').toString();
    final hd = youtubeThumbnailHd(_id);
    Widget img(String url, {Widget Function()? onError}) => CachedNetworkImage(
          imageUrl: url,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          placeholder: (_, __) => const ColoredBox(color: Colors.black),
          errorWidget: (_, __, ___) => onError != null ? onError() : const ColoredBox(color: Colors.black),
        );
    // HD (16:9, no bars) first; the standard thumbnail always exists.
    return img(hd, onError: () => img(fallback.isNotEmpty ? fallback : youtubeThumbnailStandard(_id)));
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (c != null) {
      return ColoredBox(
        color: Colors.black,
        child: Center(child: YoutubePlayer(controller: c, aspectRatio: 16 / 9)),
      );
    }
    return Stack(fit: StackFit.expand, children: [
      _thumbnail(),
      if (_failed)
        ColoredBox(
          color: Colors.black54,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(context.l10n.heroVideoUnavailable,
                  textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
            ),
          ),
        )
      else
        Center(
          child: Semantics(
            button: true,
            label: context.l10n.heroVideoPlay,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _start,
              child: Container(
                width: 64,
                height: 64,
                decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 44),
              ),
            ),
          ),
        ),
    ]);
  }
}
