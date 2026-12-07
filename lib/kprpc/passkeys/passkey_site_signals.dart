/// The `SignalPasskeys` edits (section 4 of the V2 contract, F6): the site tells Kee which of its passkeys still exist and
/// what the user is called there. The site-unknown marker (`KEE_PASSKEY_SITE_UNKNOWN`, see `passkey_removal.dart`) hides a
/// passkey from sign-in without deleting it, and a user-details signal renames the passkey's user name.
///
/// [planPasskeySiteSignal] only reads. It returns one closure per change, so the caller can ask whether anything would
/// change (an empty list means no save) and then make the changes inside its write. Each closure changes one entry, and
/// kdbx.dart takes the entry's history backup at its first change, so an entry that is not changed gets no history item.
///
/// Nothing here deletes an entry or a string that holds key material (G6), prompts, unlocks or saves. Only the marker and
/// the user name are written. Web-safe: no dart:io. Credential ids and user handles are compared as bytes and never logged.
library;

import 'dart:typed_data';

import 'package:kdbx/kdbx.dart' as k;
import 'package:keevault/kprpc/passkeys/base64url.dart';
import 'package:keevault/kprpc/passkeys/kpex_fields.dart';
import 'package:keevault/kprpc/passkeys/passkey_removal.dart';

/// What a site said with `SignalPasskeys`, already checked by the service. [rpId] is lower case.
sealed class PasskeySiteSignal {
  const PasskeySiteSignal(this.rpId);

  final String rpId;
}

/// `unknownCredential`: the site does not know [credentialId] for [rpId].
final class UnknownCredentialSignal extends PasskeySiteSignal {
  const UnknownCredentialSignal({required String rpId, required this.credentialId}) : super(rpId);

  final Uint8List credentialId;
}

/// `allAcceptedCredentials`: [acceptedCredentialIds] are all the credentials the site still accepts for [userHandle].
final class AllAcceptedCredentialsSignal extends PasskeySiteSignal {
  const AllAcceptedCredentialsSignal({
    required String rpId,
    required this.userHandle,
    required this.acceptedCredentialIds,
  }) : super(rpId);

  final Uint8List userHandle;
  final List<Uint8List> acceptedCredentialIds;
}

/// `currentUserDetails`: the site's current user name for [userHandle] is [name].
final class CurrentUserDetailsSignal extends PasskeySiteSignal {
  const CurrentUserDetailsSignal({required String rpId, required this.userHandle, required this.name}) : super(rpId);

  final Uint8List userHandle;
  final String name;
}

/// One closure per change that [signal] needs in [file]. Empty when nothing would change.
List<void Function()> planPasskeySiteSignal(k.KdbxFile file, PasskeySiteSignal signal, {required DateTime now}) {
  final edits = <void Function()>[];
  for (final entry in file.body.rootGroup.getAllEntries(enterRecycleBin: true).values) {
    edits.addAll(_entryEdits(entry, signal, now));
  }
  return edits;
}

/// The changes [signal] needs on one entry. Only a non-removed KPEX passkey with the signal's RP ID counts.
List<void Function()> _entryEdits(k.KdbxEntry entry, PasskeySiteSignal signal, DateTime now) {
  final id = livePasskeyCredentialId(entry);
  if (id == null) return const [];
  if (KpexFields.readRelyingParty(entry) != KpexFields.asciiLower(signal.rpId)) return const [];

  switch (signal) {
    case UnknownCredentialSignal():
      if (!Base64Url.bytesEqual(id, signal.credentialId)) return const [];
      return _markIfAbsent(entry, now);

    case AllAcceptedCredentialsSignal():
      if (!_sameHandle(entry, signal.userHandle)) return const [];
      final accepted = signal.acceptedCredentialIds.any((accepted) => Base64Url.bytesEqual(id, accepted));
      if (accepted) return _unmarkIfPresent(entry);
      return _markIfAbsent(entry, now);

    case CurrentUserDetailsSignal():
      if (!_sameHandle(entry, signal.userHandle)) return const [];
      return _userNameEdits(entry, signal.name);
  }
}

bool _sameHandle(k.KdbxEntry entry, Uint8List userHandle) =>
    Base64Url.bytesEqual(KpexFields.readUserHandle(entry), userHandle);

List<void Function()> _markIfAbsent(k.KdbxEntry entry, DateTime now) {
  if (isPasskeySiteUnknown(entry)) return const [];
  return [() => entry.setString(k.KdbxKey(kPasskeySiteUnknownKey), k.PlainValue(isoUtcSeconds(now)))];
}

List<void Function()> _unmarkIfPresent(k.KdbxEntry entry) {
  if (!isPasskeySiteUnknown(entry)) return const [];
  return [() => entry.setString(k.KdbxKey(kPasskeySiteUnknownKey), null)];
}

/// `currentUserDetails` on one passkey. `KPEX_PASSKEY_USERNAME` is always set to [name] when it differs. `KPXC_PASSKEY_USERNAME`
/// only when the entry has it. The entry's UserName changes only for an entry whose authentication methods are exactly
/// `passkey`, and only when it equalled the passkey's user name before this signal. The title is never changed.
List<void Function()> _userNameEdits(k.KdbxEntry entry, String name) {
  final edits = <void Function()>[];
  final oldPasskeyName = KpexFields.readUserName(entry);
  final current = entry.getString(k.KdbxKey(KpexFields.userName))?.getText();
  if (current != name) {
    edits.add(() => entry.setString(k.KdbxKey(KpexFields.userName), k.PlainValue(name)));
  }
  final kpxc = entry.getString(k.KdbxKey(KpexFields.kpxcUserName));
  if (kpxc != null && kpxc.getText() != name) {
    edits.add(() => entry.setString(k.KdbxKey(KpexFields.kpxcUserName), k.PlainValue(name)));
  }

  final methods = entry.browserSettings.authenticationMethods ?? const <String>[];
  final passkeyOnly = methods.length == 1 && methods.first == 'passkey';
  final userName = entry.getString(k.KdbxKeyCommon.USER_NAME)?.getText() ?? '';
  if (passkeyOnly && userName == oldPasskeyName && userName != name) {
    edits.add(() => entry.setString(k.KdbxKeyCommon.USER_NAME, k.PlainValue(name)));
  }
  return edits;
}

/// `yyyy-MM-ddTHH:mm:ssZ` in UTC, the form the server uses for every time in its replies.
String isoUtcSeconds(DateTime value) {
  final t = value.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year.toString().padLeft(4, '0')}-${two(t.month)}-${two(t.day)}T'
      '${two(t.hour)}:${two(t.minute)}:${two(t.second)}Z';
}
