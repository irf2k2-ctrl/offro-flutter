import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:offro_user/core/youtube/youtube_hero_logic.dart';

String keyOf(String v) => v.trim();
bool okUrl(String v) => v.startsWith('http') || v.startsWith('data:image') || v.startsWith('data:video');

void main() {
  group('cleanVideoId', () {
    test('accepts exactly 11 url-safe characters', () {
      expect(cleanVideoId('dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
      expect(cleanVideoId(' dQw4w9WgXcQ '), 'dQw4w9WgXcQ');
    });
    test('rejects anything else', () {
      for (final v in [null, '', 'short', 'dQw4w9WgXcQx', 'dQw4w9Wg cQ', 'https://youtu.be/dQw4w9WgXcQ']) {
        expect(cleanVideoId(v), '');
      }
    });
  });

  group('heroSlidesFromMedia', () {
    final media = [
      {'type': 'media', 'url': 'https://cdn.example/a.jpg'},
      {'type': 'youtube', 'url': 'https://www.youtube.com/watch?v=dQw4w9WgXcQ', 'video_id': 'dQw4w9WgXcQ', 'title': 'T', 'thumbnail_url': 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg'},
      {'type': 'media', 'url': 'https://res.cloudinary.com/x/video/upload/b.mp4'},
    ];

    test('returns null when the server sent no media list (legacy path stays in charge)', () {
      expect(heroSlidesFromMedia(null, okUrl: okUrl, exploreUrl: '', keyOf: keyOf), isNull);
      expect(heroSlidesFromMedia('x', okUrl: okUrl, exploreUrl: '', keyOf: keyOf), isNull);
    });

    test('keeps the server order and marks only YouTube entries as YouTube', () {
      final s = heroSlidesFromMedia(media, okUrl: okUrl, exploreUrl: '', keyOf: keyOf)!;
      expect(s.length, 3);
      expect(s.map((e) => e['provider']).toList(), [null, 'youtube', null]);
      expect(s[1]['video_id'], 'dQw4w9WgXcQ');
      expect(isYoutubeSlide(s[1]), isTrue);
      expect(isYoutubeSlide(s[0]), isFalse);
      expect(s[0]['image_url'], 'https://cdn.example/a.jpg'); // Cloudinary slides have the same shape as before
      expect(s[2]['id'], startsWith('mb_'));
    });

    test('a YouTube slide also carries its thumbnail as a plain image', () {
      final s = heroSlidesFromMedia(media, okUrl: okUrl, exploreUrl: '', keyOf: keyOf)!;
      expect(s[1]['image'], 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg');
    });

    test('Explore City flag works for either source and only on the matching entry', () {
      var s = heroSlidesFromMedia(media, okUrl: okUrl, exploreUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ', keyOf: keyOf)!;
      expect(s.map((e) => e['_explore_city'] == true).toList(), [false, true, false]);
      s = heroSlidesFromMedia(media, okUrl: okUrl, exploreUrl: 'https://cdn.example/a.jpg', keyOf: keyOf)!;
      expect(s.map((e) => e['_explore_city'] == true).toList(), [true, false, false]);
    });

    test('malformed or unusable entries are skipped, never shown', () {
      final s = heroSlidesFromMedia([
        {'type': 'youtube', 'url': 'u', 'video_id': 'bad'},
        {'type': 'youtube', 'url': '', 'video_id': 'dQw4w9WgXcQ'},
        'junk',
        {'type': 'media', 'url': 'ftp://nope'},
        {'type': 'media', 'url': 'https://cdn.example/ok.jpg'},
      ], okUrl: okUrl, exploreUrl: '', keyOf: keyOf)!;
      expect(s.length, 1);
      expect(s.single['image_url'], 'https://cdn.example/ok.jpg');
    });

    test('missing thumbnail falls back to the standard YouTube thumbnail', () {
      final s = heroSlidesFromMedia([
        {'type': 'youtube', 'url': 'u', 'video_id': 'dQw4w9WgXcQ'}
      ], okUrl: okUrl, exploreUrl: '', keyOf: keyOf)!;
      expect(s.single['image_url'], youtubeThumbnailStandard('dQw4w9WgXcQ'));
      expect(youtubeThumbnailHd('dQw4w9WgXcQ'), contains('maxresdefault'));
    });
  });

  group('player errors', () {
    test('are classified for a friendly message', () {
      expect(classifyPlayerError('videoNotFound'), HeroVideoFailure.unavailable);
      expect(classifyPlayerError('cannotFindVideo'), HeroVideoFailure.unavailable);
      expect(classifyPlayerError('notEmbeddable'), HeroVideoFailure.notEmbeddable);
      expect(classifyPlayerError('html5Error'), HeroVideoFailure.other);
      expect(classifyPlayerError('whatever'), HeroVideoFailure.other);
    });
  });

  group('visibleFraction (stop playback when scrolled away)', () {
    test('fully visible, half, off-screen above and below', () {
      expect(visibleFraction(top: 100, height: 300, viewportHeight: 800), 1.0);
      expect(visibleFraction(top: -150, height: 300, viewportHeight: 800), 0.5);
      expect(visibleFraction(top: -400, height: 300, viewportHeight: 800), 0.0);
      expect(visibleFraction(top: 900, height: 300, viewportHeight: 800), 0.0);
      expect(visibleFraction(top: 650, height: 300, viewportHeight: 800), 0.5);
      expect(visibleFraction(top: 0, height: 0, viewportHeight: 800), 0.0);
      expect(kHeroMinVisibleFraction, 0.5);
    });
  });

  group('wiring (source checks)', () {
    String read(String p) => File(p).readAsStringSync();

    test('pubspec declares the YouTube player and keeps video_player for existing banners', () {
      final s = read('pubspec.yaml');
      expect(s, contains('youtube_player_iframe:'));
      expect(s, contains('video_player:'));
    });

    test('main.dart uses the YouTube card only for YouTube slides; everything else still goes through PromoSliderCard', () {
      final s = read('lib/main.dart');
      expect(s, contains('isYoutubeSlide(sl)'));
      expect(s, contains('PromoSliderCard('));
      expect(s, contains('heroSlidesFromMedia('));
      expect(s, contains('mbRaw is List')); // the legacy path is still there
    });

    test('the player is created only on tap, closed on dispose and never autoplays on its own', () {
      final s = read('lib/core/widgets/youtube_hero_slide.dart');
      expect(s, contains('onTap: _start'));
      expect(s, contains('showControls: true'));
      expect(s, contains('c.close()'));
      expect(s, contains('static _YoutubeHeroSlideState? _active'));
      expect(s, contains('didPushNext'));
      expect(s, contains('AppLifecycleState.resumed'));
      expect(s, contains('visibleFraction('));
      expect(s, isNot(contains('Hero(')));
    });

    test('user-visible text comes from l10n (EN + AR) and the keys exist in both ARB files', () {
      final w = read('lib/core/widgets/youtube_hero_slide.dart');
      expect(w, contains('context.l10n.heroVideoUnavailable'));
      expect(w, contains('context.l10n.heroVideoPlay'));
      for (final f in ['lib/l10n/app_en.arb', 'lib/l10n/app_ar.arb']) {
        final a = read(f);
        expect(a, contains('"heroVideoPlay"'), reason: f);
        expect(a, contains('"heroVideoUnavailable"'), reason: f);
      }
    });

    test('merchant and WhatsApp video code does not use the YouTube player', () {
      expect(read('lib/screens/merchant/merchant_screens.dart'), isNot(contains('youtube')));
      expect(read('lib/core/widgets/store_cards.dart'), isNot(contains('youtube_player_iframe')));
    });
  });
}
