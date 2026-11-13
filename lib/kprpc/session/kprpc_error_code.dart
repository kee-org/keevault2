/// KeePassRPC error codes (`Models/DataExchange/ErrorCode.cs:3-17`).
///
/// On the wire the code is the enum **name** (Jayrock writes `"AUTH_FAILED"`, not 8), so [name] is what gets sent.
enum KprpcErrorCode {
  success(0),
  unknown(1),
  invalidMessage(2),
  unrecognisedProtocol(3),
  versionClientTooLow(4),
  versionClientTooHigh(5),
  authClientSecurityLevelTooLow(6),
  authServerSecurityLevelTooLow(7),
  authFailed(8),
  authRestart(9),
  authExpired(10),
  authInvalidParam(11),
  authMissingParam(12);

  const KprpcErrorCode(this.number);

  /// The numeric value from `ErrorCode.cs`. Not sent on the wire.
  final int number;

  /// The name that goes on the wire, for example `AUTH_FAILED`.
  String get wireName => _wireNames[this]!;
}

const Map<KprpcErrorCode, String> _wireNames = {
  KprpcErrorCode.success: 'SUCCESS',
  KprpcErrorCode.unknown: 'UNKNOWN',
  KprpcErrorCode.invalidMessage: 'INVALID_MESSAGE',
  KprpcErrorCode.unrecognisedProtocol: 'UNRECOGNISED_PROTOCOL',
  KprpcErrorCode.versionClientTooLow: 'VERSION_CLIENT_TOO_LOW',
  KprpcErrorCode.versionClientTooHigh: 'VERSION_CLIENT_TOO_HIGH',
  KprpcErrorCode.authClientSecurityLevelTooLow: 'AUTH_CLIENT_SECURITY_LEVEL_TOO_LOW',
  KprpcErrorCode.authServerSecurityLevelTooLow: 'AUTH_SERVER_SECURITY_LEVEL_TOO_LOW',
  KprpcErrorCode.authFailed: 'AUTH_FAILED',
  KprpcErrorCode.authRestart: 'AUTH_RESTART',
  KprpcErrorCode.authExpired: 'AUTH_EXPIRED',
  KprpcErrorCode.authInvalidParam: 'AUTH_INVALID_PARAM',
  KprpcErrorCode.authMissingParam: 'AUTH_MISSING_PARAM',
};
