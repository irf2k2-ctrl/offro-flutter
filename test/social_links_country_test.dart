// Country-wise social links: the request path only carries a country when one is known (older behaviour otherwise).
// Run: flutter test test/social_links_country_test.dart   (not run in the authoring sandbox: no Flutter toolchain there)
import 'package:flutter_test/flutter_test.dart';
import 'package:offro_user/core/services/api_service.dart';

void main() {
  tearDown(() => Api.customerCountry = null);

  test('no country known -> plain /social (exactly what older apps sent)', () {
    Api.customerCountry = null;
    expect(Api.socialPath(), '/social');
    expect(Api.socialPath(''), '/social');
  });

  test('an explicit country wins and is upper-cased', () {
    Api.customerCountry = 'IN';
    expect(Api.socialPath('sa'), '/social?country=SA');
  });

  test('the signed-in customer country is used when none is passed', () {
    Api.customerCountry = 'JO';
    expect(Api.socialPath(), '/social?country=JO');
  });

  test('an invalid country is never sent', () {
    Api.customerCountry = null;
    expect(Api.socialPath('Saudi'), '/social');
  });
}
