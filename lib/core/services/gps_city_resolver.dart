// lib/core/services/gps_city_resolver.dart
// Merchant Add/Edit Store -> "Current Location": decides which name may fill the City field (pure Dart: no Flutter, no network).
//
// WHY: the server's reverse geocode takes the first of city / town / county / village, which in many countries is a neighbourhood
// ("Abdoun", "Al Rabyah") rather than the city ("Amman"). The app used to copy that value straight into City. This resolver cross-checks it
// with the area the server returned and with what the device's own geocoder says (locality, subLocality, subAdministrativeArea,
// administrativeArea) and NEVER accepts a name that is the neighbourhood as the city.
//
// Fallback order for an INTERNATIONAL account (first that applies wins; "usable" = not the neighbourhood):
//   1. the server city, usable and independently confirmed: a known city, or the device locality / admin area names it too
//   2. the device locality, usable and confirmed the same way (known city, or the sub-admin / admin area names it too)
//   3. the device locality alone (a typed locality is the device geocoder's own city-level answer)
//   4. the device sub-administrative area - ONLY as a known city (it is usually a district / county, never trusted on its own)
//   5. the device administrative area - ONLY as a known city (city-states, municipalities)
//   6. nothing: City stays empty so the merchant picks it. An unverified server city is NOT trusted here (the device gave no
//      confirmation), and a neighbourhood is never put in City.
// An INDIA / unknown-country account keeps the old behaviour: steps 1-2, then the server city when it is usable (3'), then 3-5.

/// Everything the resolver may look at. Empty strings mean "not provided".
class GpsCityInputs {
  const GpsCityInputs({
    this.backendCity = '',
    this.backendArea = '',
    this.deviceLocality = '',
    this.deviceSubLocality = '',
    this.deviceSubAdminArea = '',
    this.deviceAdminArea = '',
  });
  final String backendCity;
  final String backendArea;
  final String deviceLocality;
  final String deviceSubLocality;
  final String deviceSubAdminArea;
  final String deviceAdminArea;
}

/// [city] is null when none could be confirmed. [demotedToArea] is the rejected neighbourhood name (to show as the Area when the
/// server gave none), otherwise ''.
class GpsCityResult {
  const GpsCityResult({this.city, this.demotedToArea = '', this.rejectedBackendCity = false});
  final String? city;
  final String demotedToArea;
  final bool rejectedBackendCity;
}

/// Administrative words a geocoder adds around a city name ("Amman Governorate", "Greater London"): dropped only for comparing.
const _qualifiers = <String>{
  'governorate', 'province', 'region', 'municipality', 'city', 'district', 'emirate', 'prefecture', 'county', 'state', 'greater',
  'محافظة', 'منطقة', 'مدينة', 'بلدية', 'امارة', 'إمارة', 'امانة', 'أمانة',
};

String _fold(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[ً-ٰٟـ]'), '')
    .replaceAll(RegExp('[أإآ]'), 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه');

final Set<String> _qualifierKeys = _qualifiers.map(_fold).toSet();

/// Comparison key of a place name: case, punctuation, spacing and qualifier words ignored. Empty when nothing is left.
String _key(String? s) => _fold(s ?? '')
    .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
    .where((w) => w.isNotEmpty && !_qualifierKeys.contains(w))
    .join(' ');

/// Pick the city for a GPS fix. [trustUnverifiedServerCity] is true only for India / unknown-country accounts (existing behaviour kept). [isKnownCity] says whether a name is a real city the app already knows (the account country's City
/// Master, or India's bundled list); it is the only thing that can vouch for a name that is also a neighbourhood.
GpsCityResult resolveGpsCity(GpsCityInputs i, {required bool Function(String name) isKnownCity, bool trustUnverifiedServerCity = false}) {
  String t(String s) => s.trim();
  final b = t(i.backendCity), l = t(i.deviceLocality), s = t(i.deviceSubAdminArea), a = t(i.deviceAdminArea);

  final hoods = <String>{
    for (final n in [i.backendArea, i.deviceSubLocality]) if (_key(n).isNotEmpty) _key(n),
  };
  bool known(String n) => n.isNotEmpty && isKnownCity(n);
  bool isHood(String n) => n.isNotEmpty && hoods.contains(_key(n)) && !known(n);
  // The server city is confirmed by a DIFFERENT component: a known city, the device locality, or the administrative area.
  // The sub-administrative area (district / county) alone never confirms a city.
  bool serverConfirmed() => known(b) || (_key(b).isNotEmpty && (_key(b) == _key(l) || _key(b) == _key(a)));
  // Locality is confirmed by a component other than itself (the server city is checked separately).
  bool localityConfirmed() => known(l) || (_key(l).isNotEmpty && (_key(l) == _key(s) || _key(l) == _key(a) || _key(l) == _key(b)));

  bool usable(String n) => n.isNotEmpty && _key(n).isNotEmpty && !isHood(n);

  String? pick;
  if (usable(b) && serverConfirmed()) {
    pick = b;
  } else if (usable(l) && localityConfirmed()) {
    pick = l;
  } else if (trustUnverifiedServerCity && usable(b)) {
    pick = b;
  } else if (usable(l)) {
    pick = l;
  } else if (usable(s) && known(s)) {
    pick = s;
  } else if (usable(a) && known(a)) {
    pick = a;
  }

  final rejected = b.isNotEmpty && (pick == null || _key(pick) != _key(b));
  final demote = (b.isNotEmpty && isHood(b) && t(i.backendArea).isEmpty) ? b : '';
  return GpsCityResult(city: pick, demotedToArea: demote, rejectedBackendCity: rejected);
}
