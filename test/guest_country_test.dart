// A guest has no account phone: the country of the detected / chosen place plays the account's role for the marketplace requests.
import 'package:flutter_test/flutter_test.dart';

import 'package:offro_user/core/services/api_service.dart';
import 'package:offro_user/core/services/country_query.dart';

void main() {
  tearDown(() => Api.customerCountry = null);

  test('a supported country is accepted (any case) and drives the stores / products / cities requests', () {
    Api.customerCountry = null;
    Api.setGuestCountry('sa');
    expect(Api.customerCountry, 'SA');
    expect(withCountryQuery('/products-public?city=Riyadh', Api.customerCountry), contains('country=SA'));
    expect(Api.citiesPath(country: Api.customerCountry), contains('country=SA'));
  });

  test('an unknown / unsupported / blank country leaves the guest without a country (unfiltered, as before)', () {
    Api.customerCountry = null;
    for (final v in [null, '', '  ', 'ZZ']) {
      Api.setGuestCountry(v);
      expect(Api.customerCountry, isNull);
    }
  });

  test('a later detection replaces the previous guest country (no mixing)', () {
    // OffrO serves IN, JO, NP, PH and SA only: both detections below are supported countries.
    Api.setGuestCountry('IN');
    expect(Api.customerCountry, 'IN');
    Api.setGuestCountry('SA');
    expect(Api.customerCountry, 'SA');
    expect(Api.citiesPath(country: Api.customerCountry), contains('country=SA'));
    expect(Api.citiesPath(country: Api.customerCountry), isNot(contains('country=IN')));
  });

  test('a country OffrO does not serve (e.g. AE) never becomes the guest country, and never wipes a valid one', () {
    Api.setGuestCountry('JO');
    Api.setGuestCountry('AE');
    expect(Api.customerCountry, 'JO');
  });
}
