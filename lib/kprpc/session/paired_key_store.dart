/// A key that pairs one client (one username) with this server, as KeePassRPC's `KeyContainerClass` does.
///
/// [keyHex] is the session key K, 64 lowercase hex characters. It is a secret. [toString] redacts it, so the model
/// can be logged or put in a debugger without leaking the key.
final class PairedKey {
  PairedKey({
    required this.username,
    required this.keyHex,
    required this.expiry,
    required this.clientName,
    required this.clientDescription,
    required this.securityLevel,
  }) : assert(RegExp(r'^[0-9a-f]{64}$').hasMatch(keyHex), 'keyHex must be 64 lowercase hex characters') {
    if (!expiry.isUtc) {
      throw ArgumentError.value(expiry, 'expiry', 'must be UTC');
    }
  }

  /// The pairing username: the UUID the client sent as `I`.
  final String username;

  /// The session key K, lowercase hex.
  final String keyHex;

  /// When the key stops being accepted (UTC). Past this instant the client must pair again.
  final DateTime expiry;

  /// The display name the client gave when it paired (`clientDisplayName`).
  final String clientName;

  /// The description the client gave when it paired (`clientDisplayDescription`).
  final String clientDescription;

  /// The server's security level when the key was stored (2 = OS-protected store, 3 = memory only).
  final int securityLevel;

  /// Whether the key has expired at [now]. C# rejects when `AuthExpires < UtcNow`
  /// (`KeePassRPCClientConnection.KPRPCReceiveSetup`), so a key is still valid at the exact instant of its expiry.
  bool isExpiredAt(DateTime now) => expiry.isBefore(now.toUtc());

  @override
  String toString() =>
      'PairedKey(username: $username, key: <redacted>, expiry: ${expiry.toIso8601String()}, '
      'securityLevel: $securityLevel)';
}

/// Where paired keys are kept between connections. Implementations: in memory (security level 3, and tests). The OS
/// stores (Keychain, Credential Manager, libsecret) implement this later.
abstract interface class PairedKeyStore {
  /// The key for [username], or null when there is none.
  Future<PairedKey?> read(String username);

  /// Stores [key], replacing any key for the same username.
  Future<void> write(PairedKey key);

  /// Removes the key for [username], if any.
  Future<void> delete(String username);

  /// Every stored key, for the settings screen.
  Future<List<PairedKey>> list();
}

/// A [PairedKeyStore] that keeps keys in memory only. They are lost when the app exits.
final class InMemoryPairedKeyStore implements PairedKeyStore {
  final Map<String, PairedKey> _keys = {};

  @override
  Future<PairedKey?> read(String username) async => _keys[username];

  @override
  Future<void> write(PairedKey key) async {
    _keys[key.username] = key;
  }

  @override
  Future<void> delete(String username) async {
    _keys.remove(username);
  }

  @override
  Future<List<PairedKey>> list() async => List.unmodifiable(_keys.values);
}
