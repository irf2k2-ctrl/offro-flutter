import 'package:flutter_test/flutter_test.dart';
import 'package:offro_user/core/services/gps_city_resolver.dart';

// Mocked data only: no Google / Nominatim / device-geocoder call is made.
void main() {
  // City Master of the account country; empty = a country with no City Master data (e.g. Jordan today).
  bool none(String _) => false;
  bool Function(String) known(Set<String> names) => (String n) => names.contains(n.trim().toLowerCase());

  group('Amman: the server returns a neighbourhood as the city', () {
    test('neighbourhood is the area too -> device locality (Amman) wins', () {
      final r = resolveGpsCity(
        const GpsCityInputs(
          backendCity: 'Al Rabyah', backendArea: 'Al Rabyah',
          deviceLocality: 'Amman', deviceSubLocality: 'Al Rabyah', deviceSubAdminArea: 'Amman', deviceAdminArea: 'Amman Governorate',
        ),
        isKnownCity: none,
      );
      expect(r.city, 'Amman');
      expect(r.rejectedBackendCity, isTrue);
    });

    test('server city is a different neighbourhood: the hierarchy (governorate) confirms Amman', () {
      final r = resolveGpsCity(
        const GpsCityInputs(
          backendCity: 'Jabal Amman', backendArea: 'Abdali',
          deviceLocality: 'Amman', deviceSubLocality: 'Abdoun', deviceAdminArea: 'Amman Governorate',
        ),
        isKnownCity: none,
      );
      expect(r.city, 'Amman');
    });

    test('device locality missing -> sub-administrative area is accepted only as a known city', () {
      const inp = GpsCityInputs(backendCity: 'Abdoun', backendArea: 'Abdoun', deviceSubLocality: 'Abdoun', deviceSubAdminArea: 'Amman');
      expect(resolveGpsCity(inp, isKnownCity: none).city, isNull);
      expect(resolveGpsCity(inp, isKnownCity: known({'amman'})).city, 'Amman');
    });

    test('exact server city is kept when it is the real city', () {
      final r = resolveGpsCity(
        const GpsCityInputs(backendCity: 'Amman', backendArea: 'Abdoun', deviceLocality: 'Amman', deviceSubLocality: 'Abdoun'),
        isKnownCity: none,
      );
      expect(r.city, 'Amman');
      expect(r.rejectedBackendCity, isFalse);
    });
  });

  group('another country, different component structure', () {
    test('London: postal-town locality + county + country-part; borough is the area', () {
      final r = resolveGpsCity(
        const GpsCityInputs(
          backendCity: 'Camden', backendArea: 'Bloomsbury',
          deviceLocality: 'London', deviceSubLocality: 'Camden', deviceSubAdminArea: 'Greater London', deviceAdminArea: 'England',
        ),
        isKnownCity: none,
      );
      expect(r.city, 'London');
    });

    test('city-state: only the administrative area is a (known) city', () {
      final r = resolveGpsCity(
        const GpsCityInputs(backendCity: 'Tanjong Pagar', backendArea: 'Tanjong Pagar', deviceSubLocality: 'Tanjong Pagar', deviceAdminArea: 'Singapore'),
        isKnownCity: known({'singapore'}),
      );
      expect(r.city, 'Singapore');
    });

    test('a known city whose name is also the area is still accepted', () {
      final r = resolveGpsCity(
        const GpsCityInputs(backendCity: 'Dubai', backendArea: 'Dubai', deviceLocality: 'Dubai'),
        isKnownCity: known({'dubai'}),
      );
      expect(r.city, 'Dubai');
    });
  });

  group('locality missing / device geocoder unavailable', () {
    test('international: an unverified server city is NOT trusted (device timeout / no placemark) -> City empty', () {
      final r = resolveGpsCity(const GpsCityInputs(backendCity: 'Irbid', backendArea: 'University District'), isKnownCity: none);
      expect(r.city, isNull);
      expect(r.rejectedBackendCity, isTrue);
    });

    test('international: server city only, no area, no device data -> still not trusted', () {
      expect(resolveGpsCity(const GpsCityInputs(backendCity: 'Zarqa'), isKnownCity: none).city, isNull);
    });

    test('international: server city that IS a known city is accepted without the device', () {
      final r = resolveGpsCity(const GpsCityInputs(backendCity: 'Irbid', backendArea: 'University District'), isKnownCity: known({'irbid'}));
      expect(r.city, 'Irbid');
    });

    test('administrative area that is not a known city is NOT used as the city', () {
      final r = resolveGpsCity(
        const GpsCityInputs(backendCity: 'Abdoun', backendArea: 'Abdoun', deviceAdminArea: 'Amman Governorate'),
        isKnownCity: none,
      );
      expect(r.city, isNull);
    });
  });

  group('sub-administrative area is a district, not a city', () {
    test('district alone never becomes the city', () {
      final r = resolveGpsCity(
        const GpsCityInputs(backendCity: 'Marka', backendArea: 'Marka', deviceSubLocality: 'Marka', deviceSubAdminArea: 'Marka District'),
        isKnownCity: none,
      );
      expect(r.city, isNull);
    });

    test('district is ignored when a real locality exists', () {
      final r = resolveGpsCity(
        const GpsCityInputs(backendCity: 'Wadi Seer', backendArea: 'Wadi Seer', deviceLocality: 'Amman', deviceSubAdminArea: 'Wadi Seer District'),
        isKnownCity: none,
      );
      expect(r.city, 'Amman');
    });

    test('district that is a known city is accepted', () {
      final r = resolveGpsCity(
        const GpsCityInputs(backendCity: 'Marka', backendArea: 'Marka', deviceSubAdminArea: 'Zarqa'),
        isKnownCity: known({'zarqa'}),
      );
      expect(r.city, 'Zarqa');
    });
  });

  group('genuine city confirmed by several components', () {
    test('server city, locality, sub-admin and admin area all agree', () {
      final r = resolveGpsCity(
        const GpsCityInputs(
          backendCity: 'Amman', backendArea: 'Abdoun',
          deviceLocality: 'Amman', deviceSubLocality: 'Abdoun', deviceSubAdminArea: 'Amman', deviceAdminArea: 'Amman Governorate',
        ),
        isKnownCity: none,
      );
      expect(r.city, 'Amman');
      expect(r.rejectedBackendCity, isFalse);
    });

    test('a locality confirmed by the admin area is used although the server city is unverified', () {
      final r = resolveGpsCity(
        const GpsCityInputs(backendCity: 'Sweileh', backendArea: 'Sweileh Centre', deviceLocality: 'Amman', deviceAdminArea: 'Amman Governorate'),
        isKnownCity: none,
      );
      expect(r.city, 'Amman');
    });
  });

  group('neighbourhood / sublocality only', () {
    test('a server neighbourhood with no reliable confirmation: City empty (also when the area differs)', () {
      final r = resolveGpsCity(
        const GpsCityInputs(backendCity: 'Al Rabyah', backendArea: 'Kuwait Circle', deviceSubLocality: 'Al Rabyah', deviceSubAdminArea: 'Capital District'),
        isKnownCity: none,
      );
      expect(r.city, isNull);
    });

    test('never treated as the city: City stays empty and the name is offered as the area', () {
      final r = resolveGpsCity(
        const GpsCityInputs(backendCity: 'Al Rabyah', deviceSubLocality: 'Al Rabyah'),
        isKnownCity: none,
      );
      expect(r.city, isNull);
      expect(r.rejectedBackendCity, isTrue);
      expect(r.demotedToArea, 'Al Rabyah');
    });

    test('the same name in another script/spacing/case is still a neighbourhood', () {
      final r = resolveGpsCity(
        const GpsCityInputs(backendCity: 'AL-RABYAH', backendArea: 'al rabyah'),
        isKnownCity: none,
      );
      expect(r.city, isNull);
      expect(r.demotedToArea, '');
    });

    test('empty input -> no city, nothing rejected', () {
      final r = resolveGpsCity(const GpsCityInputs(), isKnownCity: none);
      expect(r.city, isNull);
      expect(r.rejectedBackendCity, isFalse);
    });
  });

  group('India is unchanged', () {
    final india = known({'bengaluru', 'mumbai', 'pune'});
    test('known India city from the server is kept', () {
      final r = resolveGpsCity(
        const GpsCityInputs(backendCity: 'Bengaluru', backendArea: 'Koramangala', deviceLocality: 'Koramangala', deviceSubLocality: 'Koramangala'),
        isKnownCity: india,
        trustUnverifiedServerCity: true,
      );
      expect(r.city, 'Bengaluru');
    });

    test('server city not in the bundled list is still kept (India trusts it, as before)', () {
      final r = resolveGpsCity(const GpsCityInputs(backendCity: 'Mysuru', backendArea: 'Vijayanagar'), isKnownCity: india, trustUnverifiedServerCity: true);
      expect(r.city, 'Mysuru');
    });

    test('India still never accepts the neighbourhood as the city', () {
      final r = resolveGpsCity(const GpsCityInputs(backendCity: 'Vijayanagar', backendArea: 'Vijayanagar'), isKnownCity: india, trustUnverifiedServerCity: true);
      expect(r.city, isNull);
    });

    test('a ward returned as the server city is replaced by the real city', () {
      final r = resolveGpsCity(
        const GpsCityInputs(backendCity: 'Kothrud', backendArea: 'Kothrud', deviceLocality: 'Pune', deviceSubLocality: 'Kothrud'),
        isKnownCity: india,
        trustUnverifiedServerCity: true,
      );
      expect(r.city, 'Pune');
    });
  });
}
