// lib/core/widgets/share_earn_share.dart
// Share & Earn sharing: a branded PNG card + a caption that carries the REAL clickable referral URL and the referral code.
// Follows the Product Share Card pipeline (render off-screen -> temp PNG -> Share.shareXFiles with the caption, plain-text fallback),
// so the link stays a real link in the message (WhatsApp auto-links URLs in the caption) and is never only inside the image.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../screens/share_earn/share_earn_strings.dart';
import '../constants/app_constants.dart';
import '../design/design.dart';
import '../services/share_earn_service.dart';
import 'brand_logo.dart';

class ShareEarnImageCard extends StatelessWidget {
  static const double outerWidth = 360;
  final ShareEarnInfo info;
  final ui.Image? photo;
  const ShareEarnImageCard({super.key, required this.info, this.photo});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: outerWidth,
      color: OffroColors.primary,
      padding: const EdgeInsets.fromLTRB(28, 30, 28, 28),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        buildImageLogo(height: 38, white: true), // the existing logo asset, unmodified
        const SizedBox(height: 26),
        const Text(ShareEarnStrings.shareImageHeadline,
            style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800, height: 1.15, decoration: TextDecoration.none)),
        const SizedBox(height: 10),
        Text(ShareEarnStrings.earnLine(info.points),
            style: const TextStyle(color: OffroColors.mint, fontSize: 16, fontWeight: FontWeight.w500, height: 1.3, decoration: TextDecoration.none)),
        if (photo != null) ...[
          const SizedBox(height: 20),
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: SizedBox(height: 170, width: double.infinity, child: RawImage(image: photo, fit: BoxFit.cover)),
          ),
        ],
        const SizedBox(height: 24),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
          decoration: BoxDecoration(color: OffroColors.beige, borderRadius: BorderRadius.circular(18)),
          child: Column(children: [
            Text(ShareEarnStrings.shareImageCode.toUpperCase(),
                style: const TextStyle(color: OffroColors.primary, fontSize: 11, letterSpacing: 1.4, fontWeight: FontWeight.w600, decoration: TextDecoration.none)),
            const SizedBox(height: 4),
            Text(info.referralCode,
                style: const TextStyle(color: OffroColors.text, fontSize: 28, letterSpacing: 3, fontWeight: FontWeight.w800, decoration: TextDecoration.none)),
          ]),
        ),
      ]),
    );
  }
}

class ShareEarnShare {
  ShareEarnShare._();

  /// Caption: the campaign's share message, the clickable link on its own line, and the referral code.
  static String caption(ShareEarnInfo i) => i.shareText;

  /// Opens the system share sheet with the image + caption (text-only fallback). Returns true when a share sheet was opened. Never throws.
  static Future<bool> share(BuildContext context, ShareEarnInfo info) async {
    final text = caption(info);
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

    String path;
    try {
      final bytes = await _renderPng(context, info).timeout(const Duration(seconds: 25));
      if (bytes == null || bytes.isEmpty) return textFallback();
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/offro_share_earn_${DateTime.now().millisecondsSinceEpoch}.png');
      await f.writeAsBytes(bytes, flush: true);
      path = f.path;
    } catch (_) {
      return textFallback();
    }
    try {
      await Share.shareXFiles(
        [XFile(path, mimeType: 'image/png', name: 'offro_share_and_earn.png')],
        text: text,
        subject: 'OffrO',
        sharePositionOrigin: origin,
      );
      return true;
    } catch (_) {
      return textFallback();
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

  /// The campaign photo is optional: when it is set and loads it is included; otherwise the card is shared without it.
  static Future<ui.Image?> _loadPhoto(String url) {
    final c = Completer<ui.Image?>();
    final stream = NetworkImage(url).resolve(ImageConfiguration.empty);
    late ImageStreamListener l;
    l = ImageStreamListener((img, _) {
      if (!c.isCompleted) c.complete(img.image);
      stream.removeListener(l);
    }, onError: (e, st) {
      if (!c.isCompleted) c.complete(null);
      stream.removeListener(l);
    });
    stream.addListener(l);
    return c.future.timeout(const Duration(seconds: 8), onTimeout: () => null);
  }

  static Future<Uint8List?> _renderPng(BuildContext context, ShareEarnInfo info) async {
    if (!context.mounted) return null;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return null;
    final url = info.imageUrl(kBaseUrl);
    final photo = url.isEmpty ? null : await _loadPhoto(url);
    if (!context.mounted) return null;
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
                child: RepaintBoundary(key: key, child: ShareEarnImageCard(info: info, photo: photo)),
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
      photo?.dispose();
    }
  }
}
