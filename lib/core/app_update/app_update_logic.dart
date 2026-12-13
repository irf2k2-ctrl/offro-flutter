// lib/core/app_update/app_update_logic.dart
// Mandatory app update: pure logic (no widgets, no platform calls) so it can be unit tested.
// There is NO optional update here: a version is either supported or the app is blocked until it is updated.
import 'dart:convert';

import 'package:http/http.dart' as http;

/// "1.1.7" -> [1,1,7,0]. Numeric parts only (so 1.10.0 > 1.9.0, never a string comparison). null = unreadable.
List<int>? parseVersion(String? v) {
  final s = (v ?? '').trim();
  if (!RegExp(r'^\d{1,4}(\.\d{1,4}){1,3}$').hasMatch(s)) return null;
  final p = s.split('.').map(int.parse).toList();
  while (p.length < 4) {
    p.add(0);
  }
  return p;
}

int compareVersionParts(List<int> a, List<int> b) {
  for (int i = 0; i < 4; i++) {
    if (a[i] != b[i]) return a[i] < b[i] ? -1 : 1;
  }
  return 0;
}

/// The public, read-only policy for one platform (GET /app-version/policy). Nothing else the admin dashboard holds is sent to the app.
class AppUpdatePolicy {
  final String platform;
  final bool enforce;
  final String minVersion;
  final int minBuild;
  final String storeUrl;
  final String message;
  const AppUpdatePolicy({
    required this.platform,
    required this.enforce,
    required this.minVersion,
    required this.minBuild,
    required this.storeUrl,
    required this.message,
  });

  /// null when the payload is not a usable policy (the caller then fails open).
  static AppUpdatePolicy? fromJson(dynamic j) {
    if (j is! Map) return null;
    final b = j['min_build'];
    return AppUpdatePolicy(
      platform: (j['platform'] ?? '').toString(),
      enforce: j['enforce'] == true,
      minVersion: (j['min_version'] ?? '').toString(),
      minBuild: b is num ? b.toInt() : (int.tryParse((b ?? '').toString()) ?? 0),
      storeUrl: (j['store_url'] ?? '').toString(),
      message: (j['message'] ?? '').toString(),
    );
  }

  /// True only when enforcement is on AND the installed (version, build) is older than the minimum.
  /// Same version with a lower build is blocked; a newer version is never blocked; an unreadable version never blocks (fail open).
  bool blocks(String installedVersion, int installedBuild) {
    if (!enforce) return false;
    final cur = parseVersion(installedVersion);
    final min = parseVersion(minVersion);
    if (cur == null || min == null) return false;
    final c = compareVersionParts(cur, min);
    if (c != 0) return c < 0;
    return installedBuild < minBuild;
  }
}

/// Fetches the policy. ANY problem (offline, timeout, non-200, bad JSON, empty base URL) returns null = fail open: users are never locked out
/// of the app because the policy service is unreachable.
class AppUpdateService {
  final String baseUrl;
  final Future<http.Response> Function(Uri uri) _get;
  final Duration timeout;
  AppUpdateService({required this.baseUrl, Future<http.Response> Function(Uri uri)? get, this.timeout = const Duration(seconds: 6)})
      : _get = get ?? ((u) => http.get(u));

  Future<AppUpdatePolicy?> fetch(String platform) async {
    if (baseUrl.isEmpty) return null;
    try {
      final r = await _get(Uri.parse('$baseUrl/app-version/policy?platform=$platform')).timeout(timeout);
      if (r.statusCode != 200) return null;
      return AppUpdatePolicy.fromJson(json.decode(r.body));
    } catch (_) {
      return null;
    }
  }
}

/// The installed app's version + build.
class InstalledApp {
  final String version;
  final int build;
  const InstalledApp(this.version, this.build);
}

/// One check: returns the policy ONLY when the installed app must update, otherwise null (supported, disabled, or policy unavailable).
Future<AppUpdatePolicy?> checkForRequiredUpdate({
  required Future<InstalledApp?> Function() installed,
  required Future<AppUpdatePolicy?> Function() policy,
}) async {
  try {
    final app = await installed();
    if (app == null) return null;
    final p = await policy();
    if (p == null) return null;
    return p.blocks(app.version, app.build) ? p : null;
  } catch (_) {
    return null;
  }
}
