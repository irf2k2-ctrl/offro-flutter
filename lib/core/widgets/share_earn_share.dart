// lib/core/widgets/share_earn_share.dart
// Share & Earn sharing. What goes out: ONLY the campaign's referral card image (the original file, unchanged: no crop, no resize, no text
// drawn on it, no referral code) plus a caption with the share message and the real clickable branded link.
// Android: the image + caption go straight to WhatsApp (or WhatsApp Business) through a small native channel; anything that fails
// (WhatsApp not installed, iOS, channel missing) falls back to the normal share sheet, then to a text-only share. Never throws.
// If no campaign image is configured (or it cannot be downloaded) a plain branded card (logo, headline, points line) is generated instead.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../screens/share_earn/share_earn_strings.dart';
import '../constants/app_constants.dart';
import '../design/design.dart';
import '../l10n/l10n.dart';
import '../services/share_earn_service.dart';
import 'brand_logo.dart';

/// Fallback card only (no campaign image). Never shows the referral code. Every text sits inside its own padded area.
class ShareEarnImageCard extends StatelessWidget {
  static const double outerWidth = 360;
  final ShareEarnInfo info;
  const ShareEarnImageCard({super.key, required this.info});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: outerWidth,
      color: OffroColors.primary,
      padding: const EdgeInsets.fromLTRB(28, 30, 28, 32),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        buildImageLogo(height: 38, white: true), // the existing logo asset, unmodified
        const SizedBox(height: 26),
        Text(context.l10n.shareEarnImageHeadline,
            style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800, height: 1.15, decoration: TextDecoration.none)),
        const SizedBox(height: 10),
        Text(context.l10n.shareEarnEarn(info.points),
            style: const TextStyle(color: OffroColors.mint, fontSize: 16, fontWeight: FontWeight.w500, height: 1.3, decoration: TextDecoration.none)),
      ]),
    );
  }
}

class ShareEarnShare {
  ShareEarnShare._();

  static const MethodChannel _whatsapp = MethodChannel('com.offro.app/whatsapp_share');

  /// Caption: the share message and the clickable link; no referral code line. Arabic app language: the translated message
  /// (Translation Management key `shareEarnShareMessage`); otherwise the country's admin-configured message, as before.
  static String caption(BuildContext context, ShareEarnInfo i) {
    final l = context.l10n;
    final lang = (Localizations.maybeLocaleOf(context) ?? const Locale('en')).languageCode;
    var msg = lang == 'ar' ? l.shareEarnShareMessage : i.shareMessage;
    if (msg.trim().isEmpty) msg = l.shareEarnShareMessage;
    final link = i.referralLink.trim();
    if (link.isEmpty) return i.shareText; // older server answer: keep what it built
    return [msg.trim(), link].join('\n');
  }

  /// Returns true when WhatsApp or a share sheet was opened for this action. Never throws.
  static Future<bool> share(BuildContext context, ShareEarnInfo info) async {
    final text = caption(context, info);
    if (text.trim().isEmpty) return false;
    final origin = _origin(context);

    Future<bool> textFallback() async {
      try {
        await Share.share(text, subject: 'OffrO', sharePositionOrigin: origin);
        return true;
      } catch (_) {
        return false;
      }
    }

    String? path;
    String mime = 'image/png';
    String ext = 'png';
    try {
      final url = info.imageUrl(kBaseUrl);
      final original = url.isEmpty ? null : await _downloadOriginal(url);
      Uint8List? bytes = original?.bytes;
      if (original != null) {
        mime = original.type.mime;
        ext = original.type.ext;
      } else if (context.mounted) {
        bytes = await _renderPng(context, info).timeout(const Duration(seconds: 25));
      }
      if (bytes == null || bytes.isEmpty) return textFallback();
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/offro_share_earn_${DateTime.now().millisecondsSinceEpoch}.$ext');
      await f.writeAsBytes(bytes, flush: true);
      path = f.path;
    } catch (_) {
      return textFallback();
    }

    if (await _openWhatsApp(path, mime, text)) return true;
    try {
      await Share.shareXFiles(
        [XFile(path, mimeType: mime, name: 'offro_share_and_earn.$ext')],
        text: text,
        subject: 'OffrO',
        sharePositionOrigin: origin,
      );
      return true;
    } catch (_) {
      return textFallback();
    }
  }

  /// Android only: straight into WhatsApp (then WhatsApp Business) with the image and caption. false = not possible -> share sheet.
  static Future<bool> _openWhatsApp(String path, String mime, String text) async {
    if (!Platform.isAndroid) return false;
    try {
      return (await _whatsapp.invokeMethod<bool>('share', {'path': path, 'mime': mime, 'text': text})) == true;
    } catch (_) {
      return false;
    }
  }

  /// The campaign image exactly as uploaded (bytes untouched). null when it cannot be fetched or is not an image.
  static Future<({Uint8List bytes, ({String ext, String mime}) type})?> _downloadOriginal(String url) async {
    try {
      final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 12));
      if (r.statusCode != 200 || r.bodyBytes.isEmpty) return null;
      final t = sniffImageType(r.bodyBytes);
      if (t == null) return null;
      return (bytes: r.bodyBytes, type: t);
    } catch (_) {
      return null;
    }
  }

  static Rect? _origin(BuildContext context) {
    try {
      final box = context.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize || box.size.isEmpty) return null;
      return box.localToGlobal(Offset.zero) & box.size;
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List?> _renderPng(BuildContext context, ShareEarnInfo info) async {
    if (!context.mounted) return null;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return null;
    try {
      await precacheImage(const AssetImage('assets/logo_white.png'), context);
    } catch (_) {}
    if (!context.mounted) return null;

    final key = GlobalKey();
    final mq = MediaQuery.maybeOf(context);
    final entry = OverlayEntry(
      builder: (ctx) => Positioned(
        left: -6000, // far off-screen: laid out and painted, never visible
        top: 0,
        width: ShareEarnImageCard.outerWidth,
        height: 1600,
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: MediaQuery(
              data: (mq ?? MediaQuery.of(ctx)).copyWith(textScaler: TextScaler.noScaling),
              child: Align(
                alignment: Alignment.topLeft,
                child: RepaintBoundary(key: key, child: ShareEarnImageCard(info: info)),
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(entry);
    try {
      await WidgetsBinding.instance.endOfFrame;
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await WidgetsBinding.instance.endOfFrame;
      for (final ratio in const [3.0, 2.0, 1.5]) {
        try {
          final boundary = key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
          if (boundary == null) {
            await WidgetsBinding.instance.endOfFrame;
            continue;
          }
          final img = await boundary.toImage(pixelRatio: ratio);
          final data = await img.toByteData(format: ui.ImageByteFormat.png);
          img.dispose();
          if (data != null) return data.buffer.asUint8List();
        } catch (_) {}
      }
      return null;
    } finally {
      entry.remove();
    }
  }
}
