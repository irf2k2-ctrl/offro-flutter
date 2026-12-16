// Pure Dart (no Flutter / plugin imports) logic for YouTube slides in the Home hero, so it can be unit tested.
//
// The server sends `merchant_banner_media` (ordered): {type:"media", url} for the existing images / Cloudinary videos and
// {type:"youtube", url, video_id, title, thumbnail_url, duration_seconds} for YouTube videos. Older servers / apps without YouTube
// entries only have `merchant_banner` (URL list) - the caller then uses the existing code path unchanged.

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

/// A visible fraction below this stops playback (the hero scrolled out of view).
const double kHeroMinVisibleFraction = 0.5;

/// Fraction of a widget's height that is on screen, given its top (global) and height and the viewport height.
double visibleFraction({required double top, required double height, required double viewportHeight}) {
  if (height <= 0) return 0;
  final visible = (top + height).clamp(0, viewportHeight) - top.clamp(0, viewportHeight);
  return (visible / height).clamp(0.0, 1.0).toDouble();
}
