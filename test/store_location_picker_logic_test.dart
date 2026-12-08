// Store location picker - the logic (no map, no plugins): place search, choosing / moving the spot, reverse geocoding, current-location
// permission and failures, the country rule, and how a confirmed spot fills the Add / Edit Store form fields.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:offro_user/core/services/store_location_picker_logic.dart';

class FakeBackend implements StoreLocationBackend {
  List<PlacePrediction> predictions = const [];
  Object? autocompleteError;
  Map<String, PickedStoreLocation> details = {};
  Object? detailsError;
  PickedStoreLocation Function(GeoPoint p)? reverse;
  Object? reverseError;
  GeoPoint? position;
  Object? positionError;

  final List<String> queries = [];
  final List<String> sessions = [];
  final List<GeoPoint> reversed = [];
  Completer<PickedStoreLocation>? reverseGate; // lets a test answer an older request after a newer one

  @override
  Future<List<PlacePrediction>> autocomplete(String query, {required String session, GeoPoint? near}) async {
    queries.add(query);
    sessions.add(session);
    if (autocompleteError != null) throw autocompleteError!;
    return predictions;
  }

  @override
  Future<PickedStoreLocation> placeDetails(String placeId, {required String session}) async {
    sessions.add(session);
    if (detailsError != null) throw detailsError!;
    return details[placeId]!;
  }

  @override
  Future<PickedStoreLocation> reverseGeocode(GeoPoint point) async {
    reversed.add(point);
    if (reverseGate != null) return reverseGate!.future;
    if (reverseError != null) throw reverseError!;
    return reverse != null ? reverse!(point) : PickedStoreLocation(lat: point.lat, lng: point.lng, city: 'Bengaluru', state: 'Karnataka', country: 'IN');
  }

  @override
  Future<GeoPoint> currentPosition() async {
    if (positionError != null) throw positionError!;
    return position ?? const GeoPoint(12.9716, 77.5946);
  }
}

const bakery = PickedStoreLocation(
  lat: 12.9716, lng: 77.5946, address: '12 MG Road, Bengaluru, Karnataka 560001, India', city: 'Bengaluru', state: 'Karnataka',
  area: 'MG Road', country: 'IN', postalCode: '560001', placeName: 'Sunrise Bakery',
);
const pred = PlacePrediction(placeId: 'ChIJabcdefghij', text: 'Sunrise Bakery, MG Road, Bengaluru', main: 'Sunrise Bakery', secondary: 'MG Road, Bengaluru');

void main() {
  late FakeBackend be;
  var n = 0;
  StoreLocationPickerController make({String? iso = 'IN', GeoPoint? initial, String initialAddress = ''}) =>
      StoreLocationPickerController(backend: be, accountIso: iso, initial: initial, initialAddress: initialAddress, sessionFactory: () => 'session-${n++}');
  setUp(() {
    be = FakeBackend();
    n = 0;
  });

  group('place search', () {
    test('fewer than 2 characters never calls the backend', () async {
      final c = make();
      await c.runSearch('a');
      await c.runSearch('   ');
      expect(be.queries, isEmpty);
      expect(c.search, SearchStatus.idle);
    });

    test('suggestions are listed, and an empty answer is "no results"', () async {
      be.predictions = [pred];
      final c = make();
      await c.runSearch('Sunrise');
      expect(c.search, SearchStatus.results);
      expect(c.predictions.single.main, 'Sunrise Bakery');
      be.predictions = const [];
      await c.runSearch('zzzzzz');
      expect(c.search, SearchStatus.empty);
      expect(c.predictions, isEmpty);
    });

    test('a network / API error is reported, not thrown, and manual selection still works', () async {
      be.autocompleteError = Exception('offline');
      final c = make();
      await c.runSearch('Sunrise');
      expect(c.search, SearchStatus.failed);
      await c.setPoint(const GeoPoint(12.97, 77.59));
      expect(c.hasPoint, isTrue);
      expect(c.canConfirm, isTrue);
    });

    test('one search session is reused while typing and a new one starts after a place was chosen', () async {
      be.predictions = [pred];
      be.details = {pred.placeId: bakery};
      final c = make();
      await c.runSearch('Sun');
      await c.runSearch('Sunrise');
      expect(be.sessions, ['session-0', 'session-0']);
      await c.selectPrediction(pred);
      await c.runSearch('Other');
      expect(be.sessions.last, 'session-1');
    });

    test('an older, slower search never overwrites a newer one', () async {
      final slow = Completer<List<PlacePrediction>>();
      final backend = _GatedSearch(slow);
      final c2 = StoreLocationPickerController(backend: backend, accountIso: 'IN', sessionFactory: () => 's');
      final first = c2.runSearch('Sun');
      backend.next = [pred];
      await c2.runSearch('Sunrise');
      slow.complete(const []);
      await first;
      expect(c2.predictions.single.placeId, pred.placeId);
    });
  });

  group('selecting a location', () {
    test('choosing a suggestion sets the marker, the address parts and moves the camera', () async {
      be.details = {pred.placeId: bakery};
      final c = make();
      await c.selectPrediction(pred);
      expect(c.point, const GeoPoint(12.9716, 77.5946));
      expect(c.resolved!.city, 'Bengaluru');
      expect(c.resolved!.postalCode, '560001');
      expect(c.address, AddressStatus.ready);
      expect(c.cameraTarget, const GeoPoint(12.9716, 77.5946));
      expect(c.cameraSeq, 1);
      expect(c.predictions, isEmpty);
      expect(be.reversed, isEmpty, reason: 'the place details already carry the address');
    });

    test('a suggestion that cannot be read keeps the previous spot and reports the failure', () async {
      be.detailsError = Exception('boom');
      final c = make();
      await c.setPoint(const GeoPoint(10, 20), known: bakery);
      await c.selectPrediction(pred);
      expect(c.point, const GeoPoint(10, 20));
      expect(c.search, SearchStatus.failed);
      expect(c.address, AddressStatus.ready);
    });

    test('tapping the map reverse-geocodes the spot and fills the address', () async {
      final c = make();
      final done = c.setPoint(const GeoPoint(12.95, 77.6));
      expect(c.address, AddressStatus.loading);
      expect(c.canConfirm, isFalse, reason: 'not confirmable while the address is being looked up');
      await done;
      expect(c.address, AddressStatus.ready);
      expect(c.resolved!.state, 'Karnataka');
      expect(c.resolved!.lat, 12.95, reason: 'the marker coordinates win over whatever the geocoder returns');
      expect(c.canConfirm, isTrue);
    });

    test('invalid coordinates are ignored', () async {
      final c = make();
      await c.setPoint(const GeoPoint(120, 0));
      await c.setPoint(const GeoPoint(double.nan, 0));
      expect(c.hasPoint, isFalse);
      expect(c.canConfirm, isFalse);
      expect(c.confirm(), isNull);
    });
  });

  group('marker movement', () {
    test('dragging the pin re-resolves the address at the new spot', () async {
      final c = make();
      await c.setPoint(const GeoPoint(12.95, 77.6));
      be.reverse = (p) => PickedStoreLocation(lat: p.lat, lng: p.lng, city: 'Mysuru', state: 'Karnataka', country: 'IN');
      await c.setPoint(const GeoPoint(12.30, 76.65));
      expect(c.point, const GeoPoint(12.30, 76.65));
      expect(c.resolved!.city, 'Mysuru');
      expect(be.reversed.length, 2);
    });

    test('a slow answer for an old spot never replaces the address of the new spot', () async {
      final c = make();
      be.reverseGate = Completer<PickedStoreLocation>();
      final gate = be.reverseGate!;
      final first = c.setPoint(const GeoPoint(1, 1));
      be.reverseGate = null;
      be.reverse = (p) => PickedStoreLocation(lat: p.lat, lng: p.lng, city: 'New spot', country: 'IN');
      await c.setPoint(const GeoPoint(2, 2));
      gate.complete(const PickedStoreLocation(lat: 1, lng: 1, city: 'Old spot', country: 'IN'));
      await first;
      expect(c.point, const GeoPoint(2, 2));
      expect(c.resolved!.city, 'New spot');
    });

    test('when the address cannot be read the coordinates still confirm (City / State are typed on the form)', () async {
      be.reverseError = Exception('Google error');
      final c = make();
      await c.setPoint(const GeoPoint(12.95, 77.6));
      expect(c.address, AddressStatus.failed);
      expect(c.canConfirm, isTrue);
      final r = c.confirm()!;
      expect(r.lat, 12.95);
      expect(r.lng, 77.6);
      expect(r.hasAddress, isFalse);
    });
  });

  group('current location', () {
    test('uses the device position, moves the camera and resolves the address', () async {
      be.position = const GeoPoint(12.9, 77.5);
      final c = make();
      await c.useCurrentLocation();
      expect(c.point, const GeoPoint(12.9, 77.5));
      expect(c.cameraTarget, const GeoPoint(12.9, 77.5));
      expect(c.locating, isFalse);
      expect(c.notice, LocationNotice.none);
      expect(c.resolved!.city, 'Bengaluru');
    });

    for (final e in {
      PickerLocationFailure.permissionDenied: LocationNotice.permissionDenied,
      PickerLocationFailure.permissionDeniedForever: LocationNotice.permissionDeniedForever,
      PickerLocationFailure.serviceDisabled: LocationNotice.serviceOff,
      PickerLocationFailure.failed: LocationNotice.failed,
    }.entries) {
      test('${e.key.name} sets a notice and manual selection still works', () async {
        be.positionError = PickerLocationException(e.key);
        final c = make();
        await c.useCurrentLocation();
        expect(c.notice, e.value);
        expect(c.locating, isFalse);
        expect(c.hasPoint, isFalse);
        await c.setPoint(const GeoPoint(12.95, 77.6)); // choose it by hand instead
        expect(c.canConfirm, isTrue);
      });
    }

    test('an unexpected error is a "could not get location" notice, never a crash', () async {
      be.positionError = StateError('plugin missing');
      final c = make();
      await c.useCurrentLocation();
      expect(c.notice, LocationNotice.failed);
    });

    test('a later success clears the earlier notice', () async {
      be.positionError = const PickerLocationException(PickerLocationFailure.permissionDenied);
      final c = make();
      await c.useCurrentLocation();
      expect(c.notice, LocationNotice.permissionDenied);
      be.positionError = null;
      await c.useCurrentLocation();
      expect(c.notice, LocationNotice.none);
      expect(c.hasPoint, isTrue);
    });
  });

  group('confirming', () {
    test('nothing chosen = nothing to confirm', () {
      final c = make();
      expect(c.canConfirm, isFalse);
      expect(c.confirm(), isNull);
    });

    test('the confirmed location carries the marker coordinates and the address parts', () async {
      be.details = {pred.placeId: bakery};
      final c = make();
      await c.selectPrediction(pred);
      await c.setPoint(const GeoPoint(12.9720, 77.5950), known: bakery); // nudged a little
      final r = c.confirm()!;
      expect(r.lat, 12.9720);
      expect(r.lng, 77.5950);
      expect(r.city, 'Bengaluru');
      expect(r.postalCode, '560001');
    });

    test('a place in another country than the account cannot be confirmed', () async {
      be.reverse = (p) => PickedStoreLocation(lat: p.lat, lng: p.lng, city: 'Riyadh', state: 'Riyadh Province', country: 'SA');
      final c = make(iso: 'IN');
      await c.setPoint(const GeoPoint(24.7, 46.7));
      expect(c.foreignCountry, 'SA');
      expect(c.canConfirm, isFalse);
      expect(c.confirm(), isNull);
      final saudi = make(iso: 'SA');
      await saudi.setPoint(const GeoPoint(24.7, 46.7));
      expect(saudi.foreignCountry, isNull);
      expect(saudi.canConfirm, isTrue);
    });

    test('an unknown account country or unknown place country blocks nothing', () async {
      be.reverse = (p) => PickedStoreLocation(lat: p.lat, lng: p.lng, city: 'X', country: 'SA');
      final c = make(iso: null);
      await c.setPoint(const GeoPoint(24.7, 46.7));
      expect(c.canConfirm, isTrue);
      be.reverse = (p) => PickedStoreLocation(lat: p.lat, lng: p.lng, city: 'X');
      final d = make(iso: 'IN');
      await d.setPoint(const GeoPoint(24.7, 46.7));
      expect(d.canConfirm, isTrue);
    });
  });

  group('editing an existing store', () {
    test('opens at the saved spot with the saved address and no lookup', () {
      final c = make(initial: const GeoPoint(12.9716, 77.5946), initialAddress: 'Saved address');
      expect(c.point, const GeoPoint(12.9716, 77.5946));
      expect(c.resolved!.address, 'Saved address');
      expect(c.canConfirm, isTrue);
      expect(c.changed, isFalse);
      expect(c.cameraTarget, const GeoPoint(12.9716, 77.5946));
      expect(be.reversed, isEmpty);
    });

    test('moving the pin marks it changed; an invalid saved spot is ignored', () async {
      final c = make(initial: const GeoPoint(12.9716, 77.5946));
      await c.setPoint(const GeoPoint(13.0, 77.6));
      expect(c.changed, isTrue);
      final bad = make(initial: const GeoPoint(999, 999));
      expect(bad.hasPoint, isFalse);
    });
  });

  group('response parsing', () {
    test('PickedStoreLocation.fromMap reads the backend shape; the marker coordinates can override', () {
      final p = PickedStoreLocation.fromMap({
        'lat': 12.9716, 'lng': '77.5946', 'state': ' Karnataka ', 'city': 'Bengaluru', 'area': 'MG Road', 'address': 'A',
        'country': 'in', 'postal_code': '560001', 'place_name': 'Sunrise',
      });
      expect(p.lat, 12.9716);
      expect(p.lng, 77.5946);
      expect(p.state, 'Karnataka');
      expect(p.country, 'IN');
      expect(p.postalCode, '560001');
      final q = PickedStoreLocation.fromMap({'city': 'X'}, lat: 1, lng: 2);
      expect(q.lat, 1);
      expect(q.lng, 2);
      expect(PickedStoreLocation.fromMap({'city': 'X'}).hasAddress, isTrue);
      expect(PickedStoreLocation.fromMap({}).hasAddress, isFalse);
    });

    test('a prediction without a place id is dropped; a missing main text falls back to the full text', () {
      expect(PlacePrediction.fromMap({'text': 'x'}), isNull);
      final p = PlacePrediction.fromMap({'place_id': 'ChIJ1', 'text': 'Full text'})!;
      expect(p.main, 'Full text');
      expect(p.secondary, '');
    });
  });

  group('filling the Add Store form', () {
    const states = ['Karnataka', 'Tamil Nadu'];
    const cities = {'Karnataka': ['Bengaluru', 'Mysuru']};

    test('coordinates use 6 decimals; state and city take the app\'s spelling; area / address / postal are filled', () {
      const p = PickedStoreLocation(lat: 12.97161234567, lng: 77.5, state: 'karnataka', city: 'BENGALURU', area: ' MG Road ', address: 'Addr', postalCode: '560001');
      final f = storeFormLocationFromPicked(p, knownStates: states, citiesByState: cities);
      expect(f.lat, '12.971612');
      expect(f.lng, '77.500000');
      expect(f.state, 'Karnataka');
      expect(f.city, 'Bengaluru');
      expect(f.area, 'MG Road');
      expect(f.address, 'Addr');
      expect(f.postal, '560001');
    });

    test('a state / city that is not in the lists is kept as the place reports it (other countries)', () {
      const p = PickedStoreLocation(lat: 24.7, lng: 46.7, state: 'Riyadh Province', city: 'Riyadh', country: 'SA');
      final f = storeFormLocationFromPicked(p, knownStates: states, citiesByState: cities);
      expect(f.state, 'Riyadh Province');
      expect(f.city, 'Riyadh');
    });

    test('a part the place does not have is cleared, never left from an earlier spot', () {
      const p = PickedStoreLocation(lat: 12.9, lng: 77.5, state: 'Karnataka');
      final f = storeFormLocationFromPicked(p, knownStates: states, citiesByState: cities);
      expect(f.city, '');
      expect(f.area, '');
      expect(f.address, '');
      expect(f.postal, '');
    });
  });
}

/// A backend whose first search answer is held back, to prove stale answers are ignored.
class _GatedSearch implements StoreLocationBackend {
  final Completer<List<PlacePrediction>> slow;
  List<PlacePrediction> next = const [];
  var _calls = 0;
  _GatedSearch(this.slow);

  @override
  Future<List<PlacePrediction>> autocomplete(String query, {required String session, GeoPoint? near}) {
    _calls++;
    return _calls == 1 ? slow.future : Future.value(next);
  }

  @override
  Future<PickedStoreLocation> placeDetails(String placeId, {required String session}) => throw UnimplementedError();
  @override
  Future<PickedStoreLocation> reverseGeocode(GeoPoint point) => throw UnimplementedError();
  @override
  Future<GeoPoint> currentPosition() => throw UnimplementedError();
}
