// A YouTube video slide for the Home hero (admin-added videos in Default Merchant Banner).
//
// The hero shows the video's thumbnail with a play button. Tapping it opens the dedicated full-screen player (youtube_player_overlay.dart);
// no WebView exists on Home. When that page is closed Home is exactly as it was. If the video cannot be played, the hero shows the OffrO
// fallback (thumbnail, a calm message and "Watch on YouTube").
import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/app_constants.dart' show kPrimary;
import '../l10n/l10n.dart';
import '../youtube/youtube_hero_logic.dart';
import 'youtube_player_overlay.dart';

class YoutubeHeroSlide extends StatefulWidget {
  final Map<String, dynamic> slide;
  final VoidCallback? onPlayStarted; // Home stops its timed slide rotation
  final VoidCallback onEnded; // finished or failed -> Home shows the next slide
  final VoidCallback? onResume; // closed before the end -> Home re-arms its rotation on the same slide

  const YoutubeHeroSlide({super.key, required this.slide, this.onPlayStarted, required this.onEnded, this.onResume});

  @override
  State<YoutubeHeroSlide> createState() => _YoutubeHeroSlideState();
}

class _YoutubeHeroSlideState extends State<YoutubeHeroSlide> {
  Timer? _failTimer;
  bool _failed = false;
  bool _opening = false;

  String get _id => cleanVideoId(widget.slide['video_id']);

  Future<void> _open() async {
    if (_opening || _failed || _id.isEmpty) return;
    _opening = true;
    widget.onPlayStarted?.call();
    YoutubeOverlayResult result = YoutubeOverlayResult.closed;
    try {
      result = await showYoutubePlayerOverlay(context, videoId: _id);
    } finally {
      _opening = false;
    }
    if (!mounted) return;
    switch (heroActionAfterPlayer(result, hasResumeCallback: widget.onResume != null)) {
      case HeroAfterPlayer.fallback:
        _fail();
      case HeroAfterPlayer.advance:
        widget.onEnded(); // finished: next slide, rotation resumes
      case HeroAfterPlayer.resume:
        widget.onResume!.call(); // closed early: stay on this slide, rotation re-armed
    }
  }

  void _fail() {
    if (!mounted) return;
    setState(() => _failed = true);
    _failTimer?.cancel();
    _failTimer = Timer(const Duration(seconds: 10), () {
      if (mounted) widget.onEnded(); // the fallback stays long enough to use the button, then the hero moves on
    });
  }

  @override
  void dispose() {
    _failTimer?.cancel();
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

  Future<void> _openInYoutube() async {
    final url = youtubeWatchUrl(_id);
    if (url.isEmpty) return;
    _failTimer?.cancel(); // the customer is using the panel: do not move on under their finger
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('[Offro][youtube] open in YouTube failed: ${e.runtimeType}');
    }
  }

  /// OffrO fallback when YouTube cannot play the video here: the thumbnail, a calm message and a way to watch on YouTube.
  Widget _fallbackPanel(BuildContext context) {
    return Stack(fit: StackFit.expand, children: [
      const ColoredBox(color: Color(0x99000000)),
      Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Image.asset('assets/logo_white.png', height: 28, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
            const SizedBox(height: 14),
            Text(context.l10n.heroVideoUnavailable,
                textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
            const SizedBox(height: 14),
            ElevatedButton.icon(
              onPressed: _openInYoutube,
              icon: const Icon(Icons.play_circle_outline_rounded, size: 20),
              label: Text(context.l10n.heroVideoWatchOnYoutube),
              style: ElevatedButton.styleFrom(
                  backgroundColor: kPrimary,
                  foregroundColor: Colors.white,
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12)),
            ),
          ]),
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(fit: StackFit.expand, children: [
      _thumbnail(),
      if (_failed)
        _fallbackPanel(context)
      else
        Center(
          child: Semantics(
            button: true,
            label: context.l10n.heroVideoPlay,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _open,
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
