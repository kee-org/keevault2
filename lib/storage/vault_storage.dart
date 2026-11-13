import 'dart:typed_data';

import 'vault_storage_io.dart' if (dart.library.js_interop) 'vault_storage_web.dart' as impl;

class StoredBytes {
  final Uint8List bytes;
  final DateTime lastModified;

  const StoredBytes(this.bytes, this.lastModified);
}

/// Durable storage for vault files, addressed by relative keys that use '/' as the separator. The files on each
/// platform have identical content and layout so that a file can be moved between platforms (and, on iOS, so that the
/// native AutoFill extension can share the files).
///
/// Keys: `local_user/current.kdbx`, `{userIdB64url}/current.kdbx`, `{userIdB64url}/staged.kdbx`,
/// `{userIdB64url}/autofill.kdbx`, `{userIdB64url}/backup-{ms}.kdbx`
abstract class VaultStorage {
  /// Null if the key does not exist or cannot be read.
  Future<StoredBytes?> read(String key);

  /// Null if the key does not exist.
  Future<DateTime?> lastModified(String key);

  /// Replaces any existing value. The data is durable before this completes and a failure leaves the previous value
  /// intact. Returns the last modified time of the new value.
  Future<DateTime> write(String key, Uint8List bytes);

  Future<bool> exists(String key);

  /// Completes normally if the key does not exist.
  Future<void> delete(String key);

  /// Overwrites the destination. Throws if the source does not exist.
  Future<void> copy(String fromKey, String toKey);

  /// All keys that start with [prefix], in ascending order.
  Future<List<String>> list(String prefix);
}

VaultStorage createVaultStorage() => impl.createVaultStorage();

/// Keys must be relative, use '/' only and contain no empty or dot segments.
void checkVaultStorageKey(String key) {
  if (key.isEmpty || key.startsWith('/') || key.contains('\\') || key.contains('\u0000')) {
    throw ArgumentError.value(key, 'key', 'Invalid vault storage key');
  }
  for (final segment in key.split('/')) {
    if (segment.isEmpty || segment == '.' || segment == '..') {
      throw ArgumentError.value(key, 'key', 'Invalid vault storage key');
    }
  }
}
