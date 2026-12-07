/// Keeps passkey private keys out of what the KeePassRPC services send to the browser extension.
///
/// A KeePassXC-compatible passkey is stored as entry strings: `KPEX_PASSKEY_PRIVATE_KEY_PEM` holds the PKCS#8 key, and
/// the other `KPEX_PASSKEY_*` strings hold its identifiers. The browser never needs the key itself, because signing
/// happens in the vault. An entry's field configuration can still point at any entry string, through a valuePath, a
/// placeholder template, a `{REF:...}`, or a free-text search, so every value that leaves the service passes through
/// the functions here.
///
/// Pure Dart with no `dart:io`, so it runs on the web too.
library;

import 'package:kdbx/kdbx.dart' as k;

import 'package:keevault/kprpc/passkeys/kpex_fields.dart';

/// The length of the windows of a key body that are searched for in an output. Shorter bodies are searched whole.
const int _windowLength = 40;

final RegExp _whitespace = RegExp(r'\s+');

/// True when [name] is an entry string that holds a passkey secret: the private key PEM, or any other
/// `KPEX_PASSKEY_PRIVATE...` string (V2-C6). Case-insensitive, and no separator is needed after the prefix.
bool isPrivateKeyFieldName(String name) => name.toUpperCase().startsWith(KpexFields.privatePrefix);

/// True when [name] is any KeePassXC passkey string. Case-insensitive.
bool isPasskeyFieldName(String name) => name.toUpperCase().startsWith(KpexFields.prefix);

/// True when a placeholder template or a valuePath refers to a passkey private key. Case-insensitive, so it also catches
/// `{s:kpex_passkey_private_key_pem}`, and the T-CONV and REF forms that wrap the name.
bool templateMentionsPrivateKey(String template) => template.toUpperCase().contains(KpexFields.privatePrefix);

/// The whitespace-free base64 body of a PEM text: every line that is not a BEGIN or END line, joined together. Text
/// without armour lines is taken as a body too.
String pemBodyOf(String pem) {
  final out = StringBuffer();
  for (final line in pem.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('-----')) continue;
    out.write(trimmed.replaceAll(_whitespace, ''));
  }
  return out.toString();
}

/// The bodies of the passkey private keys stored in [entry], without whitespace. Empty bodies are left out.
List<String> _privateKeyBodiesOf(k.KdbxEntry entry) {
  final out = <String>[];
  for (final kv in entry.stringEntries) {
    if (!isPrivateKeyFieldName(kv.key.key)) continue;
    final body = pemBodyOf(kv.value?.getText() ?? '');
    if (body.isNotEmpty) out.add(body);
  }
  return out;
}

/// Returns [value] unless it carries a passkey private key of [entry], in which case it returns ''.
///
/// A value is withheld when it contains `PRIVATE KEY` (case-insensitive, so a PEM header from any entry is caught), or
/// when it contains the whitespace-free body of one of the entry's private keys, or a [_windowLength]-character window
/// of that body (case-sensitive). Whitespace is ignored in [value], so a key that was re-wrapped still matches. The
/// window test is what catches a private key that a placeholder or a custom string copied in part.
String filterOutput(k.KdbxEntry entry, String value) {
  if (value.isEmpty) return value;
  if (value.toUpperCase().contains('PRIVATE KEY')) return '';
  return withoutKeyMaterial(entry, value);
}

/// Returns [value] unless it contains the whitespace-free body of one of [entry]'s passkey private keys, or a
/// [_windowLength]-character window of that body (case-sensitive, whitespace in [value] ignored); then it returns ''.
///
/// Unlike [filterOutput] it does not reject text that merely contains `PRIVATE KEY`, so it is safe inside the shared
/// placeholder resolver, which other features (such as the SSH agent's passphrase lookup) use too. Values that leave
/// the KeePassRPC service still go through [filterOutput].
String withoutKeyMaterial(k.KdbxEntry entry, String value) {
  if (value.isEmpty) return value;

  final bodies = _privateKeyBodiesOf(entry);
  if (bodies.isEmpty) return value;

  final compact = value.replaceAll(_whitespace, '');
  for (final body in bodies) {
    if (compact.contains(body)) return '';
    if (body.length < _windowLength) continue;
    for (var start = 0; start + _windowLength <= body.length; start++) {
      if (compact.contains(body.substring(start, start + _windowLength))) return '';
    }
  }
  return value;
}
