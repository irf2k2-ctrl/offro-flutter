// lib/core/services/referral_capture.dart
// OffrO Share & Earn - AUTOMATIC referral capture. No code is ever typed by the customer.
//
//   * App already installed : the referral link opens the app (Android App Link / iOS Universal Link on theoffro.com, or the staging
//                             offro:// link from the join page) and `app_links` delivers it here.
//   * First install (Android): Google Play passes the link's `referrer` (ref=CODE&t=SERVER_TIME) to the Play Install Referrer on the
//                             first launch. Only available for Play Store installs.
//   * iPhone first install   : Apple provides no install referrer; see docs in the release notes (not guaranteed, no manual fallback).
//
// A captured code is turned into a server-side CLAIM (POST /share-earn/claim: starts the 30-day window and locks the campaign
// configuration). Only the claim id is kept on the device and it is sent with registration. The backend still decides everything:
// eligibility, one referrer per recipient, the OTP gate and the credit. The first attribution on a device is never overwritten.
import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:play_install_referrer/play_install_referrer.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/app_constants.dart';
import 'api_service.dart';
import 'prefs_service.dart';

class ReferralLink {
  final String code;
  final int? openedAtSeconds; // server time of the link open (from the landing page), when known
  const ReferralLink(this.code, [this.openedAtSeconds]);
}

final RegExp _codeRe = RegExp(r'^[A-Z0-9]{6,12}$');

String? _cleanCode(String? v) {
  final c = (v ?? '').replaceAll(RegExp(r'[\s-]+'), '').toUpperCase();
  return _codeRe.hasMatch(c) ? c : null;
}

int? _seconds(String? v) {
  final n = int.tryParse(v ?? '');
  return (n != null && n > 0) ? n : null;
}

/// The ONLY production host a referral link may use (the host verified for Android App Links / iOS Universal Links). No subdomain,
/// no `www.`: the App Links configuration lists exactly this host.
const String kReferralProductionHost = 'theoffro.com';

/// True for a Staging deployment host: the first label contains "staging" (the same rule the backend's security middleware uses).
bool isStagingHost(String host) {
  final first = host.toLowerCase().split('.').first;
  return first.contains('staging');
}

/// The staging host a build may accept join links from: the build's own configured API host, and only when that is a staging host.
/// A production build therefore never accepts a staging link, and a staging build accepts exactly its own staging host.
String referralStagingHostFor(String apiBaseUrl) {
  final host = (Uri.tryParse(apiBaseUrl)?.host ?? '').toLowerCase();
  return (host.isNotEmpty && isStagingHost(host)) ? host : '';
}

/// A referral link the app can act on, or null. Accepted shapes (nothing else):
///   https://theoffro.com/open?ref=CODE                         production App Link / Universal Link
///   https://<exact staging API host>/share-earn/join?ref=CODE  staging join page (only in a staging build)
///   offro://share-earn/join?ref=CODE                           the installed app, opened from the join page
/// Hosts are compared for EXACT equality (so theoffro.com.evil.com, evil-theoffro.com, www.theoffro.com and theoffro.co are rejected),
/// the scheme must be https (not http), and a link with credentials in it or a non-default port is rejected.
ReferralLink? parseReferralUri(Uri? u, {String stagingHost = ''}) {
  if (u == null) return null;
  final scheme = u.scheme.toLowerCase();
  final host = u.host.toLowerCase();
  if (scheme == 'offro') {
    final code = _cleanCode(u.queryParameters['ref']);
    if (code == null || host != 'share-earn' || u.path != '/join' || u.userInfo.isNotEmpty || u.hasPort) return null;
    return ReferralLink(code, _seconds(u.queryParameters['t']));
  }
  if (scheme != 'https' || u.userInfo.isNotEmpty || (u.hasPort && u.port != 443)) return null;
  // The short link is https://<host>/r/CODE; the longer /open?ref=CODE (production) and /share-earn/join?ref=CODE (staging) still count.
  final short = u.pathSegments.length == 2 && u.pathSegments[0] == 'r';
  final production = host == kReferralProductionHost && (u.path == '/open' || short);
  final staging =
      stagingHost.isNotEmpty && host == stagingHost.toLowerCase() && isStagingHost(host) && (u.path == '/share-earn/join' || short);
  if (!production && !staging) return null;
  final code = _cleanCode(short ? u.pathSegments[1] : u.queryParameters['ref']);
  if (code == null) return null;
  return ReferralLink(code, _seconds(u.queryParameters['t']));
}

/// The Play Install Referrer value (`ref=CODE&t=123`), or null.
ReferralLink? parseInstallReferrer(String? referrer) {
  if (referrer == null || referrer.trim().isEmpty) return null;
  try {
    final q = Uri(query: referrer.trim()).queryParameters;
    final code = _cleanCode(q['ref']);
    return code == null ? null : ReferralLink(code, _seconds(q['t']));
  } catch (_) {
    return null;
  }
}

class ReferralCapture {
  ReferralCapture._();

  static const _kClaim = 'share_earn_claim_id';
  static const _kExpires = 'share_earn_claim_expires';
  static const _kInstall = 'share_earn_install_id';
  static const _kReferrerChecked = 'share_earn_install_referrer_checked';

  static bool _started = false;
  static StreamSubscription<Uri>? _sub;

  /// Call once at app start. Never throws and never blocks start-up.
  static Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      // Created early so a cold-start link is delivered; the stream also delivers links that arrive while the app runs.
      _sub = AppLinks().uriLinkStream.listen((u) => handleUri(u), onError: (_) {});
    } catch (e) {
      debugPrint('[OffrO] referral link listener unavailable: $e');
    }
    unawaited(_checkInstallReferrer());
  }

  static Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
    _started = false;
  }

  static Future<void> handleUri(Uri? u) async {
    final link = parseReferralUri(u, stagingHost: referralStagingHostFor(kBaseUrl));
    if (link != null) await capture(link);
  }

  /// Turns a referral link into a claim, once. Skipped when this device already has a live claim (first attribution wins) or when a
  /// customer is already signed in (an existing customer is never a new referral).
  static Future<void> capture(ReferralLink link) async {
    try {
      if (await _hasLiveClaim()) return;
      final session = await Prefs.get();
      if ((session['token'] ?? '').isNotEmpty) return;
      final r = await Api.shareEarnClaim(link.code, await _installId(), link.openedAtSeconds);
      if (r['valid'] != true) return;
      final p = await SharedPreferences.getInstance();
      await p.setString(_kClaim, '${r['claim_id']}');
      await p.setString(_kExpires, '${r['expires_at'] ?? ''}');
    } catch (e) {
      debugPrint('[OffrO] referral capture skipped: $e');
    }
  }

  static Future<bool> _hasLiveClaim() async => (await pendingClaimId()).isNotEmpty;

  /// The claim to send with registration, or '' (none, or its 30-day window already ended).
  static Future<String> pendingClaimId() async {
    try {
      final p = await SharedPreferences.getInstance();
      final id = p.getString(_kClaim) ?? '';
      if (id.isEmpty) return '';
      final exp = DateTime.tryParse(p.getString(_kExpires) ?? '');
      if (exp != null && !exp.toUtc().isAfter(DateTime.now().toUtc())) {
        await clear();
        return '';
      }
      return id;
    } catch (_) {
      return '';
    }
  }

  static Future<void> clear() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove(_kClaim);
      await p.remove(_kExpires);
    } catch (_) {}
  }

  static Future<String> _installId() async {
    final p = await SharedPreferences.getInstance();
    var id = p.getString(_kInstall) ?? '';
    if (id.length < 8) {
      final r = Random.secure();
      id = 'in${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${r.nextInt(1 << 32).toRadixString(36)}';
      await p.setString(_kInstall, id);
    }
    return id;
  }

  /// Android only, first launch only: read the Play Install Referrer once.
  static Future<void> _checkInstallReferrer() async {
    try {
      if (kIsWeb || !Platform.isAndroid) return;
      final p = await SharedPreferences.getInstance();
      if (p.getBool(_kReferrerChecked) == true) return;
      final details = await PlayInstallReferrer.installReferrer;
      await p.setBool(_kReferrerChecked, true);
      final link = parseInstallReferrer(details.installReferrer);
      if (link != null) await capture(link);
    } catch (e) {
      // Not installed from Google Play (for example a sideloaded test build) or Play Services unavailable: nothing to capture.
      debugPrint('[OffrO] install referrer unavailable: $e');
    }
  }
}
