import 'package:keevault/kprpc/dto/icon.dart';
import 'package:keevault/kprpc/dto/json_support.dart';
import 'package:keevault/kprpc/dto/passkey_dtos.dart';

/// `Models/DataExchange/V2/LightEntry2.cs`. An entry in a list, without its fields.
class LightEntry2 implements KprpcJsonObject {
  LightEntry2({
    this.urls,
    this.title,
    this.uniqueID,
    this.usernameValue,
    this.usernameName,
    this.icon,
    this.authenticationMethods,
    this.expiryTime,
    this.passwordLeaked,
    this.passwordLeakCount,
    this.passkey,
  });

  factory LightEntry2.fromJson(Map<String, dynamic> json) =>
      LightEntry2.fromReader(KprpcJsonReader('LightEntry2', json));

  factory LightEntry2.fromReader(KprpcJsonReader reader) => LightEntry2(
    urls: reader.stringList('urls'),
    title: reader.string('title'),
    uniqueID: reader.string('uniqueID'),
    usernameValue: reader.string('usernameValue'),
    usernameName: reader.string('usernameName'),
    icon: reader.object('icon', Icon.fromJson),
    authenticationMethods: reader.stringList('authenticationMethods'),
    expiryTime: reader.string('expiryTime'),
    passwordLeaked: reader.boolean('passwordLeaked'),
    passwordLeakCount: reader.integer('passwordLeakCount'),
    passkey: reader.object('passkey', EntryPasskeySummary.fromJson),
  );

  /// URL, plus the alternative URLs of the entry's browser settings.
  final List<String>? urls;
  final String? title;

  /// Hex UUID.
  final String? uniqueID;
  final String? usernameValue;

  /// Name of the username field, `username` by default.
  final String? usernameName;
  final Icon? icon;
  final List<String>? authenticationMethods;

  /// When the entry expires, as an ISO 8601 UTC string (`yyyy-MM-ddTHH:mm:ssZ`, as KeePassRPC writes it), or null if it
  /// does not expire. Written by AddEntry and UpdateEntry: null (absent) leaves the expiry unchanged on update, an
  /// empty string clears it, and a time sets it (see `EntryExpiry.ParseDtoValue`). Requires
  /// KPRPC_FEATURE_ENTRY_EXPIRY_WRITE.
  final String? expiryTime;

  /// Whether the password is known to have appeared in a data breach, according to the status field written by the
  /// third-party KeePass plugin "HIBP Offline Check". True = the plugin reports the password as pwned, false = reports
  /// it as secure, null (absent) = no status recorded or an unrecognised one. Output only: read from the entry and
  /// never written back. Requires KPRPC_FEATURE_PASSWORD_LEAK_STATUS.
  final bool? passwordLeaked;

  /// The number of times the password was found in breach data, when the plugin recorded it alongside a pwned status.
  /// Null (absent) otherwise (no status, not pwned, or no count). Output only. Requires
  /// KPRPC_FEATURE_PASSWORD_LEAK_STATUS.
  final int? passwordLeakCount;

  /// The passkey summary of the entry (section 2a of the V2 contract), or null. Sent on light entries and on full
  /// entries alike, only when the client has KPRPC_FEATURE_PASSKEYS and the server offers passkeys, and only for an
  /// entry with a live passkey. It holds the RP ID, the user name, the canonical credential id and siteUnknown, and
  /// never any secret.
  final EntryPasskeySummary? passkey;

  Map<String, Object?> toJsonMembers() => {
    'urls': urls,
    'title': title,
    'uniqueID': uniqueID,
    'usernameValue': usernameValue,
    'usernameName': usernameName,
    'icon': icon?.toJson(),
    'authenticationMethods': authenticationMethods,
    'expiryTime': expiryTime,
    'passwordLeaked': passwordLeaked,
    'passwordLeakCount': passwordLeakCount,
    'passkey': passkey?.toJson(),
  };

  @override
  Map<String, dynamic> toJson() => kprpcJsonMap(toJsonMembers());
}
