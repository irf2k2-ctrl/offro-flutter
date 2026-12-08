// Country website link on the login screen: only a real web address is ever opened.
import 'package:flutter_test/flutter_test.dart';
import 'package:offro_user/screens/auth/login_screen.dart' show offroWebsiteUrl;

void main() {
  test('a valid website is kept (http/https as given, domain-like gets https)', () {
    expect(offroWebsiteUrl('https://www.theoffro.com'), 'https://www.theoffro.com');
    expect(offroWebsiteUrl(' http://sa.example.com/ar '), 'http://sa.example.com/ar');
    expect(offroWebsiteUrl('www.theoffro.com'), 'https://www.theoffro.com');
  });

  test('missing or invalid values give no website (no blank page, no invalid URL)', () {
    for (final v in ['', '   ', 'offro', '@offro', 'https://', 'https://localhost', 'javascript:alert(1)', 'mailto:a@b.com', 'a b.com', 'ftp://x.com']) {
      expect(offroWebsiteUrl(v), '', reason: v);
    }
  });
}
