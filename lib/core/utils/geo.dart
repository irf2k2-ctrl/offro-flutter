// lib/core/utils/geo.dart
//
// Single shared great-circle distance helper. Previously three private copies
// existed (main.dart x2, location_loading_screen.dart) with identical intent.
import 'dart:math' as math;

/// Haversine distance in kilometres between two lat/lng points.
double haversineKm(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371.0;
  final dLat = (lat2 - lat1) * math.pi / 180;
  final dLon = (lon2 - lon1) * math.pi / 180;
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1 * math.pi / 180) *
          math.cos(lat2 * math.pi / 180) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  final c = a.clamp(0.0, 1.0).toDouble();
  return r * 2 * math.atan2(math.sqrt(c), math.sqrt(1 - c));
}

/// TEMPORARY staging diagnostics (distance investigation). True only when the API host's first label contains "staging"; production
/// builds never show the strip.
bool isStagingApiUrl(String url) {
  final host = Uri.tryParse(url)?.host ?? '';
  return host.isNotEmpty && host.split('.').first.toLowerCase().contains('staging');
}

/// One short line per store (first [max]): raw coordinates as the API sent them, and the distance the app uses. Names and coordinates only -
/// shown on staging builds so we can see what the app received.
String distanceDiagnostics({
  required double? userLat,
  required double? userLng,
  required List<Map<String, dynamic>> stores,
  int max = 4,
}) {
  final b = StringBuffer('DIST DIAG  user=${userLat ?? '-'},${userLng ?? '-'}  stores=${stores.length}  withDist=${stores.where((s) => s['distance_km'] != null).length}');
  for (final s in stores.take(max)) {
    final n = (s['store_name'] ?? s['name'] ?? '?').toString();
    b.write('\n${n.length > 14 ? n.substring(0, 14) : n}: lat=${s['latitude']}(${s['latitude'].runtimeType}) lng=${s['longitude']}(${s['longitude'].runtimeType}) d=${s['distance_km']}');
  }
  return b.toString();
}
