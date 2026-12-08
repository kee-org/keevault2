import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/config/kee_vault_hosts.dart';

void main() {
  group('isKeeVaultOwnRpId (quick unlock plan 2.1)', () {
    test('every Kee Vault host is its own RP ID', () {
      for (final host in keeVaultOwnHosts) {
        expect(isKeeVaultOwnRpId(host), isTrue, reason: host);
      }
    });

    test('case is ignored and one trailing dot is ignored', () {
      expect(isKeeVaultOwnRpId('APP.KEE.PM'), isTrue);
      expect(isKeeVaultOwnRpId('keevault.pm.'), isTrue);
    });

    test('a parent domain of a Kee Vault host is its own RP ID', () {
      expect(isKeeVaultOwnRpId('kee.pm'), isTrue);
    });

    test('other domains are not', () {
      expect(isKeeVaultOwnRpId('example.com'), isFalse);
      expect(isKeeVaultOwnRpId('notkeevault.pm'), isFalse);
      expect(isKeeVaultOwnRpId('app.kee.pm.evil.com'), isFalse);
      expect(isKeeVaultOwnRpId(''), isFalse);
      expect(isKeeVaultOwnRpId('.'), isFalse);
    });
  });

  // Keep this list in step with EnvironmentConfig.webUrl (lib/config/environment_config.dart): each stage's web origin
  // must be a Kee Vault host. The stage is a compile-time define, so each literal is checked here instead.
  test('the host of every stage web URL is a Kee Vault host', () {
    const webUrls = ['https://app-dev.kee.pm:8087', 'https://app-beta.kee.pm', 'https://keevault.pm'];
    for (final url in webUrls) {
      expect(keeVaultOwnHosts, contains(Uri.parse(url).host), reason: url);
    }
  });
}
