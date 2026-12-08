// lib/core/widgets/disclaimer_note.dart
//
// The Disclaimer shown at the bottom of Browse All (ProductViewAllPage) and Product Detail (ProductDetailsPage).
//
//   * The wording is NEVER in the app: it is managed by an administrator (Administrator > Content & Settings > Disclaimer) and read from
//     GET /legal/disclaimer in the language the app is showing (Api.getDisclaimer). Changing it needs no new build.
//   * Shown in a mint-green box (mint fill, subtle border, rounded corners; directional, so right-to-left mirrors it).
//   * Two lines at most: bold "Disclaimer:" label, small text, and a bold dark-green "Read more" right after the ellipsis on the same line, and an (i) icon. Tapping either
//     opens a dialog with the complete text (scrollable) and an Okay button.
//   * No text yet / not reachable / empty -> nothing is shown at all (no empty box, no placeholder text).
//   * The text is cached per language for a few minutes, so opening several screens does not repeat the request.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../design/offro_tokens.dart' show OffroColors;
import '../design/offro_typography.dart' show OffroFonts;
import '../l10n/l10n.dart';
import '../services/api_service.dart';

/// Where the text comes from. The app uses Api.getDisclaimer; tests pass their own.
typedef DisclaimerLoader = Future<String> Function();

class DisclaimerCache {
  static const Duration ttl = Duration(minutes: 5);
  static final Map<String, _CacheEntry> _byLanguage = {};

  /// The cached text of [lang] while it is fresh, otherwise a new request. Only a NON-empty answer is remembered, so content an
  /// administrator adds later (or a failed request) is picked up the next time a screen opens.
  static Future<String> load(String lang, DisclaimerLoader fetch) async {
    final hit = _byLanguage[lang];
    if (hit != null && DateTime.now().difference(hit.at) < ttl) return hit.text;
    String text;
    try {
      text = (await fetch()).trim();
    } catch (_) {
      text = '';
    }
    if (text.isNotEmpty) {
      _byLanguage[lang] = _CacheEntry(text, DateTime.now());
    } else {
      _byLanguage.remove(lang);
    }
    return text;
  }

  static void clear() => _byLanguage.clear();
}

class _CacheEntry {
  final String text;
  final DateTime at;
  _CacheEntry(this.text, this.at);
}

const TextStyle _bodyStyle = TextStyle(
    fontFamily: OffroFonts.sans, fontSize: 11.5, fontWeight: FontWeight.w400, height: 1.4, color: OffroColors.secondarySolid);
const TextStyle _labelStyle = TextStyle(
    fontFamily: OffroFonts.sans, fontSize: 11.5, fontWeight: FontWeight.w700, height: 1.4, color: OffroColors.text);
const TextStyle _moreStyle = TextStyle(
    fontFamily: OffroFonts.sans,
    fontSize: 11.5,
    fontWeight: FontWeight.w700,
    height: 1.4,
    color: OffroColors.primary);

const int disclaimerMaxLines = 2;

/// " Read more" as ONE unbreakable unit (no-break spaces): it can never wrap onto a line of its own, so it always follows the
/// ellipsis on the same line. Works the same in right-to-left text.
String _moreLabel(String readMore) => '\u00A0${readMore.trim().replaceAll(RegExp(r'\s+'), '\u00A0')}';

/// The part of [text] that fits [maxLines] lines in [maxWidth] together with the label and a trailing "... Read more".
/// Returns null when the whole text already fits (then no "Read more" is needed). Pure layout: no network, no state.
String? shortenDisclaimer(String text, String label, String readMore, double maxWidth, TextDirection dir,
    {int maxLines = disclaimerMaxLines}) {
  TextPainter paint(String body, bool withMore) => TextPainter(
        text: TextSpan(children: [
          TextSpan(text: label, style: _labelStyle),
          TextSpan(text: ' $body', style: _bodyStyle),
          if (withMore) TextSpan(text: _moreLabel(readMore), style: _moreStyle),
        ]),
        textDirection: dir,
        maxLines: maxLines,
      )..layout(maxWidth: maxWidth);

  if (!paint(text, false).didExceedMaxLines) return null;
  var lo = 0, hi = text.length;
  while (lo < hi) {                                      // the longest prefix that still fits with "... Read more"
    final mid = (lo + hi + 1) >> 1;
    final cut = _safeCut(text, mid);
    if (!paint('${text.substring(0, cut).trimRight()}…', true).didExceedMaxLines) {
      lo = mid;
    } else {
      hi = mid - 1;
    }
  }
  return '${text.substring(0, _safeCut(text, lo)).trimRight()}…';
}

int _safeCut(String s, int n) {                          // never split a surrogate pair (emoji)
  if (n <= 0) return 0;
  if (n >= s.length) return s.length;
  final u = s.codeUnitAt(n - 1);
  return (u >= 0xD800 && u <= 0xDBFF) ? n - 1 : n;
}

Future<void> showDisclaimerDialog(BuildContext context, String text) {
  final l = context.l10n;
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      key: const Key('disclaimer_dialog'),
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Flexible(
              child: SingleChildScrollView(
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: l.disclaimerLabel, style: _labelStyle.copyWith(fontSize: 14)),
                    TextSpan(text: ' $text', style: _bodyStyle.copyWith(fontSize: 14, color: OffroColors.text)),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 18),
            OutlinedButton(
              key: const Key('disclaimer_okay'),
              onPressed: () => Navigator.of(ctx).pop(),
              style: OutlinedButton.styleFrom(
                foregroundColor: OffroColors.primary,
                side: const BorderSide(color: OffroColors.primary, width: 1.4),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
              ),
              child: Text(l.disclaimerOkay, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            ),
          ]),
        ),
      ),
    ),
  );
}

class DisclaimerNote extends StatefulWidget {
  /// Replaces Api.getDisclaimer (tests only).
  final DisclaimerLoader? loader;
  final EdgeInsetsGeometry padding;
  const DisclaimerNote({super.key, this.loader, this.padding = const EdgeInsets.fromLTRB(16, 14, 16, 20)});

  @override
  State<DisclaimerNote> createState() => _DisclaimerNoteState();
}

class _DisclaimerNoteState extends State<DisclaimerNote> {
  String _text = '';
  String _lang = '';
  final TapGestureRecognizer _moreTap = TapGestureRecognizer();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lang = Localizations.localeOf(context).languageCode;
    if (lang != _lang) {
      _lang = lang;
      _load(lang);
    }
  }

  Future<void> _load(String lang) async {
    final text = await DisclaimerCache.load(lang, widget.loader ?? Api.getDisclaimer);
    if (!mounted || lang != _lang) return;                    // the language changed meanwhile: that load will answer
    if (text != _text) setState(() => _text = text);
  }

  @override
  void dispose() {
    _moreTap.dispose();
    super.dispose();
  }

  void _open() => showDisclaimerDialog(context, _text);

  @override
  Widget build(BuildContext context) {
    if (_text.isEmpty) return const SizedBox.shrink();       // missing content: show nothing
    final l = context.l10n;
    final dir = Directionality.of(context);
    _moreTap.onTap = _open;
    return Padding(
      padding: widget.padding,
      // The mint-green box: mint fill, subtle border, rounded corners. Directional padding / alignment, so Arabic mirrors correctly.
      child: Container(
        key: const Key('disclaimer_box'),
        padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 10, 12),
        decoration: BoxDecoration(
          color: OffroColors.mint,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: OffroColors.borderStrong),
        ),
        child: Row(key: const Key('disclaimer_note'), crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: LayoutBuilder(builder: (context, c) {
            final short = shortenDisclaimer(_text, l.disclaimerLabel, l.disclaimerReadMore, c.maxWidth, dir);
            return Text.rich(
              key: const Key('disclaimer_text'),
              TextSpan(children: [
                TextSpan(text: l.disclaimerLabel, style: _labelStyle),
                TextSpan(text: ' ${short ?? _text}', style: _bodyStyle),
                if (short != null) TextSpan(text: _moreLabel(l.disclaimerReadMore), style: _moreStyle, recognizer: _moreTap),
              ]),
              maxLines: disclaimerMaxLines,
              overflow: TextOverflow.clip,
            );
          }),
        ),
        const SizedBox(width: 8),
        GestureDetector(
          key: const Key('disclaimer_info_icon'),
          behavior: HitTestBehavior.opaque,
          onTap: _open,
          child: const Padding(
            padding: EdgeInsets.fromLTRB(4, 1, 0, 4),
            child: Icon(Icons.info_outline_rounded, size: 16, color: OffroColors.primary),
          ),
        ),
      ]),
      ),
    );
  }
}
