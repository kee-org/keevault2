/// Every host that runs (or ran) the Kee Vault app, any version or stage. Kept in one place: the KPRPC passkey methods
/// refuse these as RP IDs, and each stage's EnvironmentConfig.webUrl must be one of them
/// (test/config/kee_vault_hosts_test.dart).
/// The Kee extension's list (src/common/vaultUrls.ts, KEE_VAULT_ORIGINS) has the same hosts.
const Set<String> keeVaultOwnHosts = {
  'app-dev.kee.pm',
  'app-beta.kee.pm',
  'app2-beta.kee.pm',
  'app.kee.pm',
  'keevault.pm',
};

/// Whether a passkey for [rpId] could be used on a Kee Vault origin: the RP ID is one of [keeVaultOwnHosts] or a
/// parent domain of one (a page on app.kee.pm may use the RP ID kee.pm). ASCII case-insensitive; a trailing dot is
/// ignored.
bool isKeeVaultOwnRpId(String rpId) {
  var id = rpId.toLowerCase();
  if (id.endsWith('.')) id = id.substring(0, id.length - 1);
  if (id.isEmpty) return false;
  for (final host in keeVaultOwnHosts) {
    if (host == id || host.endsWith('.$id')) return true;
  }
  return false;
}
