/// The `PASSKEY_*` error codes of the passkey methods (plan spec 14.2), with the names and values of KeePassRPC's
/// `PasskeyErrorCodes.cs`. P4.3 maps them to JSON-RPC errors; the store and the durable write use them directly.
///
/// A message starts with the code and never contains a secret: no ids, handles, challenges, keys or entry strings.
library;

/// The codes, as KeePassRPC names them.
class PasskeyErrorCodes {
  PasskeyErrorCodes._();

  static const String featureMissing = 'PASSKEY_FEATURE_MISSING';
  static const String disabled = 'PASSKEY_DISABLED';
  static const String invalidArgument = 'PASSKEY_INVALID_ARGUMENT';
  static const String rpIdInvalid = 'PASSKEY_RPID_INVALID';
  static const String clientDataMismatch = 'PASSKEY_CLIENTDATA_MISMATCH';
  static const String excluded = 'PASSKEY_EXCLUDED';
  static const String notFound = 'PASSKEY_NOT_FOUND';
  static const String uvUnavailable = 'PASSKEY_UV_UNAVAILABLE';
  static const String keyFormat = 'PASSKEY_KEY_FORMAT';
  static const String dbNotWritable = 'PASSKEY_DB_NOT_WRITABLE';
  static const String storageFailed = 'PASSKEY_STORAGE_FAILED';
  static const String replay = 'PASSKEY_REPLAY';
  static const String dbLocked = 'PASSKEY_DB_LOCKED';
  static const String internal = 'PASSKEY_INTERNAL';
}

/// A passkey operation that failed with one of the [PasskeyErrorCodes]. [message] starts with [code] and holds no secret.
class PasskeyError implements Exception {
  const PasskeyError(this.code, this.message);

  final String code;

  /// Human-readable, starts with [code] when shown through [toString]. Never contains a secret.
  final String message;

  @override
  String toString() => 'PasskeyError: $code: $message';
}
