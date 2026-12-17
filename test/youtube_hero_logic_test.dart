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

  group('embed identity (error 152-4 root cause)', () {
    test('origin is YouTube\'s privacy-enhanced embed host: not OffrO (iframe host in 5.2.x) and not youtube.com (error 152-4)', () {
      final u = Uri.parse(kYoutubePlayerOrigin);
      expect(kYoutubePlayerOrigin, 'https://www.youtube-nocookie.com');
      expect(u.scheme, 'https');
      expect(u.host, 'www.youtube-nocookie.com');
      expect(u.host.contains('theoffro'), isFalse);
      expect(u.host, isNot('www.youtube.com'));
      expect(u.hasPort || u.path.isNotEmpty && u.path != '/', isFalse);
    });

    test('video ids are never altered by the origin change', () {
      for (final id in ['vheem8n84lc', '-abc_DEF123']) {
        expect(cleanVideoId(id), id);
        expect(cleanVideoId(' $id '), id);
      }
      expect(cleanVideoId('vheem8n84l'), ''); // 10 chars
      expect(cleanVideoId('vheem8n84lcc'), '');
    });

    test('no OffrO domain is used as the player origin anywhere in the YouTube widgets', () {
      for (final f in ['lib/core/widgets/youtube_hero_slide.dart', 'lib/core/widgets/youtube_player_overlay.dart']) {
        final s = File(f).readAsStringSync();
        expect(s, isNot(contains('theoffro.com')), reason: f);
        expect(s, isNot(contains('kYoutubeEmbedOrigin')), reason: f);
      }
    });

    test('watch url is built only from a valid id', () {
      expect(youtubeWatchUrl('dQw4w9WgXcQ'), 'https://www.youtube.com/watch?v=dQw4w9WgXcQ');
      expect(youtubeWatchUrl('bad id'), '');
      expect(youtubeWatchUrl('https://evil.example/x'), '');
    });

    test('the player uses that origin; the fallback is OffrO branded and shows no technical data to customers', () {
      final o = File('lib/core/widgets/youtube_player_overlay.dart').readAsStringSync();
      expect(o, contains('origin: kYoutubePlayerOrigin'));
      final s = File('lib/core/widgets/youtube_hero_slide.dart').readAsStringSync();
      expect(s, contains('context.l10n.heroVideoWatchOnYoutube'));
      expect(s, contains('assets/logo_white.png'));
      expect(s, contains('LaunchMode.externalApplication'));
      expect(s, contains('context.l10n.heroVideoUnavailable'));
      final fallback = s.substring(s.indexOf('Widget _fallbackPanel'), s.indexOf('Widget build(BuildContext context)'));
      expect(fallback, isNot(contains(r'$_id')));
      expect(fallback, isNot(contains('value.error')));
    });
  });

  group('diagnostics are gone', () {
    test('no diagnostic code, panel, probe or log of player internals remains', () {
      for (final f in [
        'lib/core/widgets/youtube_hero_slide.dart',
        'lib/core/widgets/youtube_player_overlay.dart',
        'lib/core/youtube/youtube_hero_logic.dart'
      ]) {
        final s = File(f).readAsStringSync();
        for (final word in [
          'STAGING DIAG',
          '_diagnostics',
          '_diagPanel',
          '_startProbe',
          '_probeLine',
          'currentUrl',
          'getTitle',
          'showHeroVideoDiagnostics',
          'heroPlayerDiagnostic',
          'heroDiagClip',
          'youtubeEmbedUrl',
          'kBaseUrl',
        ]) {
          expect(s, isNot(contains(word)), reason: '$f contains $word');
        }
        expect(s, isNot(contains('[Offro][youtube] probe')), reason: f);
        expect(s, isNot(contains('runJavaScriptReturningResult')), reason: f);
      }
    });
  });

  group('full-screen player', () {
    String read(String p) => File(p).readAsStringSync();

    test('the hero only shows thumbnail + play button; the player lives in the overlay page', () {
      final s = read('lib/core/widgets/youtube_hero_slide.dart');
      expect(s, isNot(contains('youtube_player_iframe')));
      expect(s, isNot(contains('YoutubePlayerController')));
      expect(s, contains('onTap: _open'));
      expect(s, contains('showYoutubePlayerOverlay('));
    });

    test('overlay: close X, Android back, replay at the end, no auto close, official controls, dispose', () {
      final o = read('lib/core/widgets/youtube_player_overlay.dart');
      expect(o, contains('context.l10n.heroVideoClose'));
      expect(o, contains('context.l10n.heroVideoReplay'));
      expect(o, contains('PopScope('));
      expect(o, contains('canPop: false'));
      expect(o, contains('showControls: true'));
      expect(o, contains('aspectRatio: kYoutubeAspectRatio'));
      expect(o, contains('_controller.close()'));
      expect(o, contains('pauseVideo()')); // background
      expect(o, contains('opaque: true')); // the Home screen below is not touchable
      expect(o, contains('rootNavigator: true'));
      // ended: only the Replay panel appears; nothing pops by itself
      final onValue = o.substring(o.indexOf('void _onValue'), o.indexOf('void _finish'));
      expect(onValue, contains('PlayerState.ended'));
      final endedBranch = onValue.substring(onValue.indexOf('PlayerState.ended'));
      expect(endedBranch.split('else if').first, isNot(contains('_finish(')));
      // an error hands over to the Home fallback (thumbnail + Watch on YouTube)
      expect(onValue, contains('YoutubeOverlayResult.failed'));
    });

    test('the iframe is made to fill the WebView box (layout only, no scaling)', () {
      expect(kYoutubeFitScript, contains('width:100%!important'));
      expect(kYoutubeFitScript, contains('height:100%!important'));
      expect(kYoutubeFitScript, isNot(contains('scale')));
      expect(kYoutubeFitScript, isNot(contains('transform')));
      expect(kYoutubeAspectRatio, closeTo(16 / 9, 1e-9));
    });

    test('after the player: finished advances, closed early resumes the same slide, error shows the fallback', () {
      expect(heroActionAfterPlayer(YoutubeOverlayResult.ended, hasResumeCallback: true), HeroAfterPlayer.advance);
      expect(heroActionAfterPlayer(YoutubeOverlayResult.ended, hasResumeCallback: false), HeroAfterPlayer.advance);
      expect(heroActionAfterPlayer(YoutubeOverlayResult.closed, hasResumeCallback: true), HeroAfterPlayer.resume);
      expect(heroActionAfterPlayer(YoutubeOverlayResult.closed, hasResumeCallback: false), HeroAfterPlayer.advance); // never stalls
      expect(heroActionAfterPlayer(YoutubeOverlayResult.failed, hasResumeCallback: true), HeroAfterPlayer.fallback);
    });

    test('the slide applies that decision to its three callbacks', () {
      final s = read('lib/core/widgets/youtube_hero_slide.dart');
      expect(s, contains('heroActionAfterPlayer(result'));
      expect(s, contains('widget.onPlayStarted?.call()')); // Home cancels its timer when the player opens
      expect(s, contains('widget.onEnded()'));
      expect(s, contains('widget.onResume!.call()'));
    });

    test('Home chain (whitespace-insensitive): finish -> next slide + restart; early close -> re-arm only; play -> timer cancelled', () {
      final m = read('lib/main.dart').replaceAll(RegExp(r'\s+'), ' ');
      // the hero's callbacks, as wired where the YouTube slide is built
      expect(RegExp(r'YoutubeHeroSlide\( slide: sl, onPlayStarted: onVideoPlayStarted, onEnded: onAdvance, onResume: onManualChange\)').hasMatch(m), isTrue, reason: 'main.dart wiring changed: ' + RegExp(r'YoutubeHeroSlide\( slide: sl, onPlayStarted: onVideoPlayStarted, onEnded: onAdvance, onResume: onManualChange\)').pattern);
      // Home: finishing = advance + restart; early close (onManualChange) = the single autoplay starter; play = cancel
      expect(m, contains('onAdvance: _heroVideoDone'));
      expect(RegExp(r'onManualChange: _startSliderAutoPlay').hasMatch(m), isTrue, reason: 'main.dart wiring changed: ' + RegExp(r'onManualChange: _startSliderAutoPlay').pattern);
      expect(RegExp(r'void _heroVideoDone\(\) \{ _advanceHeroSlide\(\); _startSliderAutoPlay\(\); \}').hasMatch(m), isTrue, reason: 'main.dart wiring changed: ' + RegExp(r'void _heroVideoDone\(\) \{ _advanceHeroSlide\(\); _startSliderAutoPlay\(\); \}').pattern);
      expect(RegExp(r'void _onHeroVideoPlayStarted\(\) \{ _sliderTimer\?\.cancel\(\); \}').hasMatch(m), isTrue, reason: 'main.dart wiring changed: ' + RegExp(r'void _onHeroVideoPlayStarted\(\) \{ _sliderTimer\?\.cancel\(\); \}').pattern);
      // the old in-hero hacks are gone (they referenced a removed API)
      expect(m, isNot(contains('_hideWhileYoutubePlays')));
      expect(m, isNot(contains('YoutubeHeroSlide.playing')));
    });

    test('new l10n keys exist in EN and AR', () {
      for (final f in ['lib/l10n/app_en.arb', 'lib/l10n/app_ar.arb']) {
        final a = read(f);
        expect(a, contains('"heroVideoClose"'), reason: f);
        expect(a, contains('"heroVideoReplay"'), reason: f);
      }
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
