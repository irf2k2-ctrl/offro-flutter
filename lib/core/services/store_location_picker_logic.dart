// Store location picker: the logic, with no Flutter widgets and no plugins, so it is fully unit-testable.
// The page (screens/merchant/store_location_picker_page.dart) only draws this state; the real Google / GPS / backend calls sit behind
// [StoreLocationBackend], which the tests replace with a fake.
import 'package:flutter/foundation.dart';

import 'merchant_store_logic.dart' show otherCountryOfPlace;

/// A latitude / longitude pair (kept independent of any map plugin).
@immutable
class GeoPoint {
  final double lat;
  final double lng;
  const GeoPoint(this.lat, this.lng);

  bool get isValid => lat.isFinite && lng.isFinite && lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180;

  @override
  bool operator ==(Object other) => other is GeoPoint && other.lat == lat && other.lng == lng;
  @override
  int get hashCode => Object.hash(lat, lng);
  @override
  String toString() => 'GeoPoint($lat, $lng)';
}

double? _num(dynamic v) {
  if (v is num) return v.toDouble();
  return double.tryParse((v ?? '').toString().trim());
}

String _str(dynamic v) => (v ?? '').toString().trim();

/// What the picker hands back to the Add / Edit Store form.
@immutable
class PickedStoreLocation {
  final double lat;
  final double lng;
  final String address;
  final String city;
  final String state;
  final String area;
  final String country; // ISO code of the place, '' when unknown
  final String postalCode;
  final String placeName;
  const PickedStoreLocation({
    required this.lat,
    required this.lng,
    this.address = '',
    this.city = '',
    this.state = '',
    this.area = '',
    this.country = '',
    this.postalCode = '',
    this.placeName = '',
  });

  /// From a backend answer ( /places/details or /reverse-geocode ). [lat]/[lng] win over the map's own numbers (the marker is the truth).
  factory PickedStoreLocation.fromMap(Map<String, dynamic> m, {double? lat, double? lng}) => PickedStoreLocation(
        lat: lat ?? _num(m['lat']) ?? 0.0,
        lng: lng ?? _num(m['lng']) ?? 0.0,
        address: _str(m['address']),
        city: _str(m['city']),
        state: _str(m['state']),
        area: _str(m['area']),
        country: _str(m['country']).toUpperCase(),
        postalCode: _str(m['postal_code']),
        placeName: _str(m['place_name']),
      );

  /// Coordinates only: the address could not be read.
  factory PickedStoreLocation.coordsOnly(double lat, double lng) => PickedStoreLocation(lat: lat, lng: lng);

  PickedStoreLocation withCoords(double lat, double lng) => PickedStoreLocation(
      lat: lat, lng: lng, address: address, city: city, state: state, area: area, country: country, postalCode: postalCode, placeName: placeName);

  bool get hasAddress => address.isNotEmpty || city.isNotEmpty || state.isNotEmpty;
}

@immutable
class PlacePrediction {
  final String placeId;
  final String text;
  final String main;
  final String secondary;
  const PlacePrediction({required this.placeId, required this.text, required this.main, this.secondary = ''});

  /// null when the row has no place id (it cannot be selected).
  static PlacePrediction? fromMap(Map<String, dynamic> m) {
    final id = _str(m['place_id']);
    if (id.isEmpty) return null;
    final text = _str(m['text']);
    final main = _str(m['main']);
    return PlacePrediction(placeId: id, text: text, main: main.isEmpty ? text : main, secondary: _str(m['secondary']));
  }
}

enum PickerLocationFailure { permissionDenied, permissionDeniedForever, serviceDisabled, failed }

class PickerLocationException implements Exception {
  final PickerLocationFailure reason;
  const PickerLocationException(this.reason);
  @override
  String toString() => 'PickerLocationException($reason)';
}

/// Everything the picker needs from the outside world.
abstract class StoreLocationBackend {
  /// Suggestions for [query]; throws when the search service cannot be reached.
  Future<List<PlacePrediction>> autocomplete(String query, {required String session, GeoPoint? near});

  /// Coordinates + address of one suggestion; throws when it cannot be read.
  Future<PickedStoreLocation> placeDetails(String placeId, {required String session});

  /// Address of a spot; throws when it cannot be read (network / Google error).
  Future<PickedStoreLocation> reverseGeocode(GeoPoint point);

  /// The device position; throws [PickerLocationException] (permission denied, service off, ...).
  Future<GeoPoint> currentPosition();
}

enum AddressStatus { none, loading, ready, failed }

enum SearchStatus { idle, loading, results, empty, failed }

enum LocationNotice { none, permissionDenied, permissionDeniedForever, serviceOff, failed }

typedef SessionFactory = String Function();

int _sessionCounter = 0;
String _defaultSession() => 's${DateTime.now().microsecondsSinceEpoch}x${_sessionCounter++}';

/// State of the picker. Responses that arrive after a newer request was started are ignored (typing fast, dragging the pin quickly).
class StoreLocationPickerController extends ChangeNotifier {
  final StoreLocationBackend backend;

  /// ISO country of the merchant's account; a place in another (supported) country cannot be confirmed. null = no rule.
  final String? accountIso;
  final SessionFactory _newSession;

  StoreLocationPickerController({
    required this.backend,
    this.accountIso,
    GeoPoint? initial,
    String initialAddress = '',
    SessionFactory? sessionFactory,
  }) : _newSession = sessionFactory ?? _defaultSession {
    _session = _newSession();
    if (initial != null && initial.isValid) {
      _initial = initial;
      point = initial;
      resolved = PickedStoreLocation(lat: initial.lat, lng: initial.lng, address: initialAddress);
      address = AddressStatus.ready;
      cameraTarget = initial;
      cameraSeq = 1;
    }
  }

  late String _session;
  GeoPoint? _initial;

  GeoPoint? point;
  PickedStoreLocation? resolved;
  AddressStatus address = AddressStatus.none;

  List<PlacePrediction> predictions = const [];
  SearchStatus search = SearchStatus.idle;

  bool locating = false;
  LocationNotice notice = LocationNotice.none;

  /// Where the map should look; the page animates the camera whenever [cameraSeq] changes.
  GeoPoint? cameraTarget;
  int cameraSeq = 0;

  int _addrReq = 0;
  int _searchReq = 0;
  int _locReq = 0;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// ISO of the selected place when it lies in ANOTHER supported country than the account's, else null.
  String? get foreignCountry =>
      resolved == null ? null : otherCountryOfPlace(placeIso: resolved!.country, accountIso: accountIso);

  bool get hasPoint => point != null;

  /// The merchant can confirm once a valid spot is chosen, its address lookup has finished (it may have failed: the coordinates are
  /// still exact and City / State can be typed on the form) and it is not in another country.
  bool get canConfirm =>
      point != null && point!.isValid && address != AddressStatus.loading && address != AddressStatus.none && foreignCountry == null;

  /// The spot was changed since the picker opened (an untouched edit does not overwrite the saved store fields).
  bool get changed => point != null && point != _initial;

  /// Marker dragged, map tapped, a suggestion or the current position chosen.
  Future<void> setPoint(GeoPoint p, {PickedStoreLocation? known, bool moveCamera = false}) async {
    if (!p.isValid) return;
    point = p;
    final req = ++_addrReq;
    if (moveCamera) {
      cameraTarget = p;
      cameraSeq++;
    }
    if (known != null) {
      resolved = known.withCoords(p.lat, p.lng);
      address = AddressStatus.ready;
      _notify();
      return;
    }
    resolved = null;
    address = AddressStatus.loading;
    _notify();
    try {
      final r = await backend.reverseGeocode(p);
      if (req != _addrReq || _disposed) return;
      resolved = r.withCoords(p.lat, p.lng);
      address = AddressStatus.ready;
    } catch (_) {
      if (req != _addrReq || _disposed) return;
      resolved = PickedStoreLocation.coordsOnly(p.lat, p.lng);
      address = AddressStatus.failed;
    }
    _notify();
  }

  /// Search box text changed (the page debounces). Under 2 characters clears the list.
  Future<void> runSearch(String query) async {
    final q = query.trim();
    final req = ++_searchReq;
    if (q.length < 2) {
      predictions = const [];
      search = SearchStatus.idle;
      _notify();
      return;
    }
    search = SearchStatus.loading;
    _notify();
    try {
      final list = await backend.autocomplete(q, session: _session, near: point);
      if (req != _searchReq || _disposed) return;
      predictions = list;
      search = list.isEmpty ? SearchStatus.empty : SearchStatus.results;
    } catch (_) {
      if (req != _searchReq || _disposed) return;
      predictions = const [];
      search = SearchStatus.failed;
    }
    _notify();
  }

  void clearSearch() {
    _searchReq++;
    predictions = const [];
    search = SearchStatus.idle;
    _notify();
  }

  /// A suggestion was tapped: its details give the exact spot and the address parts in one call.
  Future<void> selectPrediction(PlacePrediction p) async {
    final req = ++_addrReq;
    _searchReq++;
    predictions = const [];
    search = SearchStatus.idle;
    address = AddressStatus.loading;
    _notify();
    try {
      final d = await backend.placeDetails(p.placeId, session: _session);
      if (req != _addrReq || _disposed) return;
      _session = _newSession(); // a Places session ends with its details request
      final pt = GeoPoint(d.lat, d.lng);
      if (!pt.isValid) throw const FormatException('bad coordinates');
      point = pt;
      resolved = d;
      address = AddressStatus.ready;
      cameraTarget = pt;
      cameraSeq++;
    } catch (_) {
      if (req != _addrReq || _disposed) return;
      address = point == null ? AddressStatus.none : AddressStatus.ready; // the previous spot stays selected
      search = SearchStatus.failed;
    }
    _notify();
  }

  /// "My location": permission denied / service off never blocks manual selection - it only sets a [notice].
  Future<void> useCurrentLocation() async {
    final req = ++_locReq;
    locating = true;
    notice = LocationNotice.none;
    _notify();
    try {
      final p = await backend.currentPosition();
      if (req != _locReq || _disposed) return;
      locating = false;
      await setPoint(p, moveCamera: true);
      return;
    } on PickerLocationException catch (e) {
      if (req != _locReq || _disposed) return;
      notice = switch (e.reason) {
        PickerLocationFailure.permissionDenied => LocationNotice.permissionDenied,
        PickerLocationFailure.permissionDeniedForever => LocationNotice.permissionDeniedForever,
        PickerLocationFailure.serviceDisabled => LocationNotice.serviceOff,
        PickerLocationFailure.failed => LocationNotice.failed,
      };
    } catch (_) {
      if (req != _locReq || _disposed) return;
      notice = LocationNotice.failed;
    }
    locating = false;
    _notify();
  }

  /// The location for the form, or null when nothing valid is chosen yet. The marker's coordinates are always the saved ones.
  PickedStoreLocation? confirm() {
    if (!canConfirm) return null;
    final p = point!;
    return (resolved ?? PickedStoreLocation.coordsOnly(p.lat, p.lng)).withCoords(p.lat, p.lng);
  }
}

/// The Add / Edit Store form's location fields for a spot confirmed on the map (all strings; '' = leave the field empty).
@immutable
class StoreFormLocation {
  final String lat;
  final String lng;
  final String state;
  final String city;
  final String area;
  final String address;
  final String postal;
  const StoreFormLocation({
    required this.lat,
    required this.lng,
    this.state = '',
    this.city = '',
    this.area = '',
    this.address = '',
    this.postal = '',
  });
}

/// Maps a picked place onto the form: coordinates with 6 decimals (the format the form and the backend already use) and State / City matched
/// case-insensitively to the app's own lists (India) so a dropdown-style value keeps its canonical spelling. The picked place is
/// authoritative: a part it does not have is '' (cleared), never left over from an earlier spot.
StoreFormLocation storeFormLocationFromPicked(
  PickedStoreLocation p, {
  Iterable<String> knownStates = const [],
  Map<String, List<String>> citiesByState = const {},
}) {
  final st = p.state.trim();
  final stateMatch = st.isEmpty ? '' : knownStates.firstWhere((s) => s.toLowerCase() == st.toLowerCase(), orElse: () => '');
  final state = stateMatch.isNotEmpty ? stateMatch : st;
  final ct = p.city.trim();
  var city = '';
  if (ct.isNotEmpty) {
    final list = citiesByState[state] ?? const <String>[];
    final m = list.firstWhere((c) => c.toLowerCase() == ct.toLowerCase(), orElse: () => '');
    city = m.isNotEmpty ? m : ct;
  }
  return StoreFormLocation(
    lat: p.lat.toStringAsFixed(6),
    lng: p.lng.toStringAsFixed(6),
    state: state,
    city: city,
    area: p.area.trim(),
    address: p.address.trim(),
    postal: p.postalCode.trim(),
  );
}
