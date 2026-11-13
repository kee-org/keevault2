import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/web/browser_family.dart';

void main() {
  test('browser family from user agent', () {
    expect(
      browserFamilyFromUserAgent(
        'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36',
      ),
      BrowserFamily.chromium,
    );
    expect(
      browserFamilyFromUserAgent(
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/130.0.0.0 Safari/537.36 Edg/130.0.0.0',
      ),
      BrowserFamily.chromium,
    );
    expect(
      browserFamilyFromUserAgent('Mozilla/5.0 (X11; Linux x86_64; rv:132.0) Gecko/20100101 Firefox/132.0'),
      BrowserFamily.firefox,
    );
    expect(
      browserFamilyFromUserAgent(
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15',
      ),
      BrowserFamily.other,
    );
    expect(browserFamilyFromUserAgent(''), BrowserFamily.other);
  });
}
