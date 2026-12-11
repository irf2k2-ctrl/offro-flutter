// lib/core/services/share_earn_service.dart
// OffrO Share & Earn (Phase 1) - data layer. Everything that decides eligibility, points or counts lives on the backend; this file only
// reads what the backend returns, reports a completed share, and remembers a referral code until the customer registers.
import 'dart:math';

import 'api_service.dart';

class ShareEarnActivity {
  final int points;
  final String date;
  const ShareEarnActivity(this.points, this.date);
}

class ShareEarnInfo {
  final bool enabled;
  final String shareText, shareMessage, terms, referralCode, referralLink, imagePath;
  final int points, maxReferrals, shared, registered;
  final bool limitReached;
  final List<ShareEarnActivity> recent;

  const ShareEarnInfo({
    this.enabled = false, this.shareText = '', this.shareMessage = '', this.terms = '', this.referralCode = '',
    this.referralLink = '', this.imagePath = '', this.points = 0, this.maxReferrals = 0, this.shared = 0, this.registered = 0,
    this.limitReached = false, this.recent = const [],
  });

  /// Absolute image URL (the backend returns a path), or '' when no image is configured.
  String imageUrl(String baseUrl) => imagePath.isEmpty ? '' : '$baseUrl$imagePath';

  factory ShareEarnInfo.fromJson(Map<String, dynamic> j) {
    int n(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
    final recent = <ShareEarnActivity>[
      for (final r in (j['recent'] is List ? j['recent'] as List : const []))
        if (r is Map) ShareEarnActivity(n(r['points']), '${r['date'] ?? ''}'),
    ];
    return ShareEarnInfo(
      enabled: j['enabled'] == true,
      shareText: '${j['share_text'] ?? ''}',
      shareMessage: '${j['share_message'] ?? ''}',
      terms: '${j['terms'] ?? ''}',
      referralCode: '${j['referral_code'] ?? ''}',
      referralLink: '${j['referral_link'] ?? ''}',
      imagePath: '${j['image_path'] ?? ''}',
      points: n(j['points']),
      maxReferrals: n(j['max_referrals']),
      shared: n(j['shared']),
      registered: n(j['registered']),
      limitReached: j['limit_reached'] == true,
      recent: recent,
    );
  }
}

/// The real type of an image from its first bytes (not from a URL), so the shared file keeps its original format. null = not an image.
({String ext, String mime})? sniffImageType(List<int> b) {
  bool at(int i, List<int> m) => b.length >= i + m.length && [for (int k = 0; k < m.length; k++) b[i + k] == m[k]].every((x) => x);
  if (at(0, const [0x89, 0x50, 0x4E, 0x47])) return (ext: 'png', mime: 'image/png');
  if (at(0, const [0xFF, 0xD8, 0xFF])) return (ext: 'jpg', mime: 'image/jpeg');
  if (at(0, const [0x52, 0x49, 0x46, 0x46]) && at(8, const [0x57, 0x45, 0x42, 0x50])) return (ext: 'webp', mime: 'image/webp');
  if (at(0, const [0x47, 0x49, 0x46, 0x38])) return (ext: 'gif', mime: 'image/gif');
  return null;
}

/// Scan-history rows plus Share & Earn credits, newest first. Rows keep the same keys the Rewards activity list already reads
/// (`store_name`, `date`, `points`); a row whose date cannot be read keeps its place relative to the other rows.
List mergeShareEarnActivity(List history, List<ShareEarnActivity> credits, {String title = 'Share & Earn reward'}) {
  final extra = [for (final c in credits) {'store_name': title, 'date': c.date, 'points': c.points, 'source': 'SHARE_AND_EARN'}];
  if (extra.isEmpty) return history;
  final all = [...history, ...extra];
  DateTime? t(dynamic r) => r is Map ? DateTime.tryParse('${r['date'] ?? ''}') : null;
  final idx = {for (int i = 0; i < all.length; i++) all[i]: i};
  all.sort((a, b) {
    final ta = t(a), tb = t(b);
    if (ta != null && tb != null) {
      final c = tb.compareTo(ta);
      if (c != 0) return c;
    }
    return idx[a]!.compareTo(idx[b]!);
  });
  return all;
}

/// My Activity > Share & Earn: the customer's own counts and Share & Earn reward credits.
class ShareEarnActivityData {
  final bool enabled, limitReached;
  final int shared, registered, maxReferrals, pointsEarned;
  final List<ShareEarnActivity> credits;
  const ShareEarnActivityData({this.enabled = false, this.limitReached = false, this.shared = 0, this.registered = 0,
      this.maxReferrals = 0, this.pointsEarned = 0, this.credits = const []});

  factory ShareEarnActivityData.fromJson(Map<String, dynamic> j) {
    int n(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
    return ShareEarnActivityData(
      enabled: j['enabled'] == true,
      limitReached: j['limit_reached'] == true,
      shared: n(j['shared']),
      registered: n(j['registered']),
      maxReferrals: n(j['max_referrals']),
      pointsEarned: n(j['points_earned']),
      credits: [
        for (final r in (j['credits'] is List ? j['credits'] as List : const []))
          if (r is Map) ShareEarnActivity(n(r['points']), '${r['date'] ?? ''}'),
      ],
    );
  }
}

class ShareEarnService {
  static Future<ShareEarnActivityData?> fetchActivity(String token) async {
    if (token.isEmpty) return null;
    try {
      return ShareEarnActivityData.fromJson(await Api.shareEarnActivity(token));
    } catch (_) {
      return null;
    }
  }

  /// The customer's campaign view, or null when it cannot be loaded (the Home card then simply stays hidden).
  static Future<ShareEarnInfo?> fetch(String token) async {
    if (token.isEmpty) return null;
    try {
      final d = await Api.shareEarnInfo(token);
      return ShareEarnInfo.fromJson(Map<String, dynamic>.from(d));
    } catch (_) {
      return null;
    }
  }

  /// Report one completed share action. Idempotent on the backend per [shareId]. Returns the refreshed info, or null on failure.
  static Future<ShareEarnInfo?> recordShare(String token, String shareId) async {
    try {
      await Api.shareEarnRecordShare(token, shareId);
    } catch (_) {
      return null;
    }
    return fetch(token);
  }

  static final _rnd = Random.secure();

  /// A fresh id for one share action (retries of the same action reuse it).
  static String newShareId() =>
      'sh${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_rnd.nextInt(1 << 32).toRadixString(36)}';

  static String clean(String v) => v.replaceAll(RegExp(r'[\s-]+'), '').toUpperCase();
  static bool looksLikeCode(String v) => RegExp(r'^[A-Z0-9]{6,12}$').hasMatch(clean(v));
}
