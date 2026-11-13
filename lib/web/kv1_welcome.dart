import 'dart:convert';

import 'package:email_validator/email_validator.dart';

import '../config/startup_link.dart';
import 'kv1_data.dart';
import 'kv1_welcome_platform_stub.dart' if (dart.library.js_interop) 'kv1_welcome_platform_web.dart' as impl;

// What a returning Kee Vault 1 (KV1) user is shown after the web cut-over to Kee Vault 2 (KV2) on the same origin: the app
// signs them in the way KV1 did (their remembered email address filled in, straight to the password) and tells them once
// what has changed.
//
// KV1's storage is only ever read, through [Kv1Data]. That the welcome has been shown is kept in KV2's own localStorage
// key (see [kv1WelcomeRecordKey]), which KV1 does not read, so a rollback to KV1 and a later second cut-over are fine.

/// The `kv.` prefix is KV2's own (like `kv.used` and `kv.kv1Recovery`), and is not one of the `flutter.` keys of the
/// shared preferences plugin.
const kv1WelcomeRecordKey = 'kv.kv1Welcome';

/// What has been shown so far.
class Kv1WelcomeRecord {
  const Kv1WelcomeRecord({this.signInShown = false, this.unlockShown = false});

  /// The notice on the sign-in screen has been dismissed (or signing in made it unnecessary).
  final bool signInShown;

  /// The message after the first unlock has been dismissed. Once this is true the welcome is finished for good.
  final bool unlockShown;

  Kv1WelcomeRecord copyWith({bool? signInShown, bool? unlockShown}) =>
      Kv1WelcomeRecord(signInShown: signInShown ?? this.signInShown, unlockShown: unlockShown ?? this.unlockShown);

  String toJson() => jsonEncode({'signIn': signInShown, 'unlock': unlockShown});

  /// Never throws: whatever is stored, it is read as "nothing shown yet" at worst.
  static Kv1WelcomeRecord fromJson(String? json) {
    if (json == null || json.isEmpty) return const Kv1WelcomeRecord();
    try {
      final decoded = jsonDecode(json);
      if (decoded is! Map) return const Kv1WelcomeRecord();
      final unlock = decoded['unlock'] == true;
      return Kv1WelcomeRecord(signInShown: unlock || decoded['signIn'] == true, unlockShown: unlock);
    } catch (_) {
      return const Kv1WelcomeRecord();
    }
  }
}

/// Where the [Kv1WelcomeRecord] is kept (one JSON string). KV2's own storage, never KV1's.
abstract class Kv1WelcomeRecordStore {
  /// The browser's localStorage under [kv1WelcomeRecordKey]. Where there is no browser, the record is only in memory.
  factory Kv1WelcomeRecordStore.browser() => impl.createKv1WelcomeRecordStore();

  String? read();
  void write(String json);
}

/// For tests, and platforms that have no KV1 data
class Kv1MemoryWelcomeRecordStore implements Kv1WelcomeRecordStore {
  Kv1MemoryWelcomeRecordStore([this.value]);

  String? value;

  @override
  String? read() => value;

  @override
  void write(String json) => value = json;
}

/// The same action as a sign-in link with the email address filled in (`#dest=signin,pfEmail=...`), which is what KV1's own
/// flow amounted to: a remembered email address went straight to the password. Without a remembered address it is just
/// "sign in", not registration.
///
/// Null (nothing to do) when KV1 left nothing here, or when the welcome has already run its course: after that a user who
/// leaves their account gets the ordinary screens again. The caller passes this on only when the address had no link of its
/// own, and `StartupLinkHandler` then only acts if Kee Vault 2 has no signed-in or remembered user of its own. The email
/// address goes into the link object only, never into the page address.
StartupLink? kv1StartupLink(Kv1Data data, Kv1WelcomeRecord record) {
  if (record.unlockShown || !data.hasLocalTraces()) return null;
  final email = data.rememberedAccountEmail()?.trim().toLowerCase();
  return StartupLink(
    destination: StartupDestination.signin,
    prefillEmail: email != null && EmailValidator.validate(email) ? email : null,
  );
}
