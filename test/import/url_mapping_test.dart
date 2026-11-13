import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/import/mapping/urls.dart';

void main() {
  group('mapUrls', () {
    test('no values gives nothing', () {
      final m = mapUrls([]);
      expect(m.primary, isNull);
      expect(m.extra, isEmpty);
      expect(m.androidPackages, isEmpty);
      expect(m.iosAppsDropped, 0);
    });

    test('the first real URL is primary and the rest are extra, deduplicated, source order', () {
      final m = mapUrls([
        '  https://a.example.com/  ',
        '',
        null,
        'https://b.example.com/',
        'https://a.example.com/',
        'https://c.example.com/',
        'https://b.example.com/',
      ]);
      expect(m.primary, 'https://a.example.com/');
      expect(m.extra, ['https://b.example.com/', 'https://c.example.com/']);
    });

    test('a duplicated primary never appears in extra', () {
      final m = mapUrls(['https://a.example.com/', 'https://a.example.com/']);
      expect(m.primary, 'https://a.example.com/');
      expect(m.extra, isEmpty);
    });

    test('android://hash@package/ gives the package, even when the hash contains / + - and =', () {
      final m = mapUrls(['android://sha256hash==@com.example.app/', 'android://Ab+c/d-e==@com.other.app/']);
      expect(m.androidPackages, ['com.example.app', 'com.other.app']);
      expect(m.primary, isNull);
      expect(m.extra, isEmpty);
    });

    test('android:// references are never stored as URLs', () {
      final m = mapUrls(['android://hash==@com.example.app/', 'https://x.example.com/']);
      expect(m.primary, 'https://x.example.com/');
      expect(m.extra, isEmpty);
    });

    test('androidapp://package gives the package', () {
      final m = mapUrls(['androidapp://com.example.app', 'https://x.example.com/']);
      expect(m.androidPackages, ['com.example.app']);
      expect(m.primary, 'https://x.example.com/');
    });

    test('package names are deduplicated across both forms', () {
      final m = mapUrls([
        'android://h==@com.example.app/',
        'androidapp://com.example.app',
        'androidapp://com.example.app',
      ]);
      expect(m.androidPackages, ['com.example.app']);
    });

    test('iosapp:// is dropped and counted', () {
      final m = mapUrls(['iosapp://id123456789', 'iosapp://id987', 'https://x.example.com/']);
      expect(m.iosAppsDropped, 2);
      expect(m.androidPackages, isEmpty);
      expect(m.primary, 'https://x.example.com/');
      expect(m.extra, isEmpty);
    });

    test('chrome:// and other browser-internal schemes are ignored', () {
      final m = mapUrls([
        'chrome://settings/passwords',
        'chrome-extension://abc/popup.html',
        'about:blank',
        'https://x.example.com/',
      ]);
      expect(m.primary, 'https://x.example.com/');
      expect(m.extra, isEmpty);
    });

    test('several junk values with no real URL are all ignored', () {
      final m = mapUrls(['chrome://settings', 'about:blank', 'n/a']);
      expect(m.primary, isNull);
      expect(m.extra, isEmpty);
    });

    test('a single junk value is kept as primary unchanged', () {
      expect(mapUrls(['n/a']).primary, 'n/a');
      expect(mapUrls(['  n/a  ']).primary, 'n/a');
      expect(mapUrls(['chrome://settings/passwords']).primary, 'chrome://settings/passwords');
      expect(mapUrls(['Example Bank']).primary, 'Example Bank');
    });

    test('the sole-value rule does not apply when there are android or ios entries', () {
      expect(mapUrls(['n/a', 'androidapp://com.example.app']).primary, isNull);
      expect(mapUrls(['n/a', 'iosapp://id1']).primary, isNull);
    });

    test('junk is dropped when a real URL is present', () {
      final m = mapUrls(['n/a', 'https://x.example.com/']);
      expect(m.primary, 'https://x.example.com/');
      expect(m.extra, isEmpty);
    });

    test('scheme-less hosts are real URLs, including localhost and a port', () {
      final m = mapUrls(['bank.example.com/login', 'localhost:8080', '192.168.1.1']);
      expect(m.primary, 'bank.example.com/login');
      expect(m.extra, ['localhost:8080', '192.168.1.1']);
    });

    test('a host with a port and no path is a real URL', () {
      final m = mapUrls(['example.com:8443']);
      expect(m.primary, 'example.com:8443');
    });

    test('a value with spaces is not a host', () {
      final m = mapUrls(['bank example.com']);
      expect(m.primary, 'bank example.com');
      expect(m.extra, isEmpty);
    });

    test('http, ftp, sftp and ssh schemes are real URLs', () {
      final m = mapUrls(['ftp://files.example.com', 'sftp://ssh.example.com', 'ssh://git.example.com']);
      expect(m.primary, 'ftp://files.example.com');
      expect(m.extra, ['sftp://ssh.example.com', 'ssh://git.example.com']);
    });
  });

  group('hostOf', () {
    test('tolerates a missing scheme', () {
      expect(hostOf('bank.example.com/login'), 'bank.example.com');
      expect(hostOf('localhost:8080'), 'localhost');
    });

    test('lower-cases and drops port and path', () {
      expect(hostOf('https://Bank.Example.com:8443/x?y=1'), 'bank.example.com');
    });

    test('null when there is no host', () {
      expect(hostOf(''), isNull);
      expect(hostOf('   '), isNull);
      expect(hostOf('n/a'), isNull);
      expect(hostOf('about:blank'), isNull);
    });
  });
}
