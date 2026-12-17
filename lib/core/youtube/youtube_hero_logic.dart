// Pure Dart (no Flutter / plugin imports) logic for YouTube slides in the Home hero, so it can be unit tested.
//
// The server sends `merchant_banner_media` (ordered): {type:"media", url} for the existing images / Cloudinary videos and
// {type:"youtube", url, video_id, title, thumbnail_url, duration_seconds} for YouTube videos. Older servers / apps without YouTube
// entries only have `merchant_banner` (URL list) - the caller then uses the existing code path unchanged.

/// Player origin for youtube_player_iframe 5.2.x. The package uses this single value as the WebView page base URL, as the iframe host and as
/// the player origin: the package default (https://www.youtube.com) is refused by YouTube (error 152-4) and an OffrO domain would become the
/// iframe host (https://theoffro.com/embed/...). YouTube's privacy-enhanced embed domain works (confirmed on a staging Android device).
const String kYoutubePlayerOrigin = 'https://www.youtube-nocookie.com';


/// Where "Watch on YouTube" opens (the standard watch page of the video). Empty for an invalid id.
String youtubeWatchUrl(String id) {
  final clean = cleanVideoId(id);
  return clean.isEmpty ? '' : 'https://www.youtube.com/watch?v=$clean';
}

final RegExp _idRe = RegExp(r'^[A-Za-z0-9_-]{11}$');

/// The 11-character id, or '' when [value] is not one.
String cleanVideoId(Object? value) {
  final s = (value ?? '').toString().trim();
  return _idRe.hasMatch(s) ? s : '';
}

String youtubeThumbnailHd(String id) => 'https://i.ytimg.com/vi/$id/maxresdefault.jpg';
String youtubeThumbnailStandard(String id) => 'https://i.ytimg.com/vi/$id/hqdefault.jpg';

bool isYoutubeSlide(Map<String, dynamic> slide) =>
    slide['provider'] == 'youtube' && cleanVideoId(slide['video_id']).isNotEmpty;

/// Builds the hero slide maps from the ordered media list. Returns null when [media] is not a list (caller keeps the legacy path).
/// [okUrl] is the same URL filter the legacy path uses; [exploreKey] compares URLs the same way as the legacy "Explore City" flag.
List<Map<String, dynamic>>? heroSlidesFromMedia(
  Object? media, {
  required bool Function(String) okUrl,
  required String exploreUrl,
  required String Function(String) keyOf,
}) {
  if (media is! List) return null;
  final out = <Map<String, dynamic>>[];
  for (final m in media) {
    if (m is! Map) continue;
    final url = (m['url'] ?? '').toString();
    if (url.isEmpty) continue;
    final explore = exploreUrl.isNotEmpty && keyOf(url) == exploreUrl;
    if (m['type'] == 'youtube') {
      final id = cleanVideoId(m['video_id']);
      if (id.isEmpty) continue; // malformed entry: never shown
      final thumb = (m['thumbnail_url'] ?? '').toString().trim();
      final image = thumb.startsWith('http') ? thumb : youtubeThumbnailStandard(id);
      out.add({
        'id': 'yt_$id',
        'title': '',
        'subtitle': '',
        'image': image, // a plain image for any code that only knows images
        'image_url': image,
        'link_url': '',
        'bg_color': '',
        'sort_order': 0,
        'city': '',
        'provider': 'youtube',
        'video_id': id,
        if (explore) '_explore_city': true,
      });
    } else {
      if (!okUrl(url)) continue;
      out.add({
        'id': 'mb_${url.hashCode.abs()}',
        'title': '',
        'subtitle': '',
        'image': url,
        'image_url': url,
        'link_url': '',
        'bg_color': '',
        'sort_order': 0,
        'city': '',
        if (explore) '_explore_city': true,
      });
    }
  }
  return out;
}

/// Why a YouTube player failed, mapped from the player's error name (see youtube_player_iframe `YoutubeError`).
enum HeroVideoFailure { unavailable, notEmbeddable, other }

HeroVideoFailure classifyPlayerError(String errorName) {
  switch (errorName) {
    case 'videoNotFound':
    case 'cannotFindVideo':
      return HeroVideoFailure.unavailable;
    case 'notEmbeddable':
      return HeroVideoFailure.notEmbeddable;
    default:
      return HeroVideoFailure.other;
  }
}

/// The player is always shown in the video's own shape.
const double kYoutubeAspectRatio = 16 / 9;

/// How a full-screen player session ended (returned by the overlay to the hero slide).
enum YoutubeOverlayResult { closed, ended, failed }

/// What the Home hero does when the full-screen player closes (pure, so the behaviour is unit tested):
/// - ended   -> [HeroAfterPlayer.advance]: show the next slide and restart the rotation (Home's `_heroVideoDone`);
/// - closed  -> [HeroAfterPlayer.resume]: stay on this slide and only re-arm the rotation timer that playing had cancelled
///              (Home's `onManualChange` = `_startSliderAutoPlay`); without that callback it falls back to advancing so the hero never stalls;
/// - failed  -> [HeroAfterPlayer.fallback]: show the OffrO fallback panel (Watch on YouTube), then move on after a delay.
enum HeroAfterPlayer { advance, resume, fallback }

HeroAfterPlayer heroActionAfterPlayer(YoutubeOverlayResult result, {required bool hasResumeCallback}) {
  switch (result) {
    case YoutubeOverlayResult.ended:
      return HeroAfterPlayer.advance;
    case YoutubeOverlayResult.failed:
      return HeroAfterPlayer.fallback;
    case YoutubeOverlayResult.closed:
      return hasResumeCallback ? HeroAfterPlayer.resume : HeroAfterPlayer.advance;
  }
}

/// Makes the YouTube iframe fill the WebView. Flutter gives the WebView the exact 16:9 box; on Android the package's page can leave the iframe
/// at the small size it measured when it was created, leaving the video as a small window inside black space. Only layout CSS - no scaling,
/// no change to the player, its controls or its branding.
const String kYoutubeFitScript = "(function(){var s=document.getElementById('offro-fit');"
    "if(!s){s=document.createElement('style');s.id='offro-fit';"
    "s.textContent='html,body{margin:0;padding:0;width:100%;height:100%;overflow:hidden;background:#000}"
    "#player,iframe{position:absolute!important;top:0;left:0;width:100%!important;height:100%!important;border:0}';"
    "document.head.appendChild(s);}})();";
