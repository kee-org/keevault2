import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/mapping/otp.dart';
import 'package:keevault/import/mapping/text_clean.dart';
import 'package:keevault/import/mapping/urls.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/keys/key_file.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/keys/openssh_key.dart';

/// The in-memory file built from a batch, plus the warnings found while building it.
///
/// [issues] only holds what the builder found. Callers add the parser's `batch.issues` themselves.
class BuildResult {
  final KdbxFile file;
  final List<ImportIssue> issues;

  const BuildResult(this.file, this.issues);
}

const _attachmentWarningBytes = 10 * 1024 * 1024;
const _unrecognisedOtpField = 'TOTP (not recognised)';
const _standardFieldNames = ['Title', 'UserName', 'Password', 'URL', 'Notes', 'otp'];
const _secretFieldWords = [
  'password',
  'pin',
  'cvv',
  'security code',
  'secret',
  'key',
  'token',
  'passcode',
  'passphrase',
];
final _tagSeparators = RegExp(r'[,;:]');
const _passkeyTag = 'Passkey';
const _randomChars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';

/// Builds a KDBX file from neutral import items.
///
/// The built file is never saved. It is copied into the destination with `KdbxFile.import`.
abstract final class ImportBatchToKdbx {
  static BuildResult build(
    ImportBatch batch, {
    required KdbxMeta destinationMeta,
    required String sourceName,
    required String sourceTag,
  }) {
    final random = Random.secure();
    final password = List.generate(32, (_) => _randomChars[random.nextInt(_randomChars.length)]).join();
    final file = KdbxFormat(null, null).create(Credentials(ProtectedValue.fromString(password)), sourceName);
    final builder = _Builder(file, destinationMeta, sourceTag);
    for (final item in batch.items) {
      builder.addItem(item);
    }
    return BuildResult(file, builder.finish());
  }
}

/// The destination's memory protection flags, read from the Meta XML. `Password` is always protected.
class _MemoryProtection {
  final bool title;
  final bool userName;
  final bool url;
  final bool notes;

  const _MemoryProtection({required this.title, required this.userName, required this.url, required this.notes});

  /// KeePass defaults when the element is missing: only passwords are protected.
  factory _MemoryProtection.of(KdbxMeta meta) {
    final values = <String, bool>{};
    for (final section in meta.node.childElements.where((e) => e.name.local == 'MemoryProtection')) {
      for (final flag in section.childElements) {
        values[flag.name.local] = flag.text.trim().toLowerCase() == 'true';
      }
    }
    return _MemoryProtection(
      title: values['ProtectTitle'] ?? false,
      userName: values['ProtectUserName'] ?? false,
      url: values['ProtectURL'] ?? false,
      notes: values['ProtectNotes'] ?? false,
    );
  }
}

class _Str {
  final KdbxKey key;
  final String value;
  final bool protected;

  const _Str(this.key, this.value, this.protected);
}

class _Past {
  final String password;
  final DateTime time;

  const _Past(this.password, this.time);
}

/// A binary to store on the entry. Key files are protected, as KeeAgent expects; the rest are not.
class _Binary {
  final String name;
  final Uint8List bytes;
  final bool protected;

  const _Binary(this.name, this.bytes, {required this.protected});
}

/// Everything about one item that is the same for the entry and its history copies.
class _Prepared {
  final String title;
  final List<_Str> strings;
  final String? password;
  final String? realm;
  final List<String> includeUrls;
  final List<String> androidPackages;
  final KdbxIcon icon;
  final List<String> tags;
  final DateTime created;
  final DateTime modified;
  final List<_Past> history;
  final List<ImportedAttachment> attachments;

  /// KeeAgent's form of an SSH key (key file, .pub and settings), made from an sshKey item's private key.
  final List<_Binary> keyFiles;

  const _Prepared({
    required this.title,
    required this.strings,
    required this.password,
    required this.realm,
    required this.includeUrls,
    required this.androidPackages,
    required this.icon,
    required this.tags,
    required this.created,
    required this.modified,
    required this.history,
    required this.attachments,
    required this.keyFiles,
  });

  /// The copy used for a second or later passkey: the same title (numbered), username, URLs, icon, tags and times, and
  /// nothing else from the item.
  _Prepared forPasskeyEntry(int number) => _Prepared(
    title: '$title (passkey $number)',
    strings: [
      for (final s in strings)
        if (s.key == KdbxKeyCommon.TITLE)
          _Str(s.key, '$title (passkey $number)', s.protected)
        else if (s.key == KdbxKeyCommon.USER_NAME || s.key == KdbxKeyCommon.URL)
          s,
    ],
    password: null,
    realm: null,
    includeUrls: includeUrls,
    androidPackages: androidPackages,
    icon: icon,
    tags: tags,
    created: created,
    modified: modified,
    history: const [],
    attachments: const [],
    keyFiles: const [],
  );
}

class _Builder {
  _Builder(this.file, KdbxMeta destinationMeta, this.sourceTag)
    : _protection = _MemoryProtection.of(destinationMeta),
      _historyMaxItems = destinationMeta.historyMaxItems.get() ?? 0,
      _matchAccuracy = destinationMeta.browserSettings.defaultMatchAccuracy,
      _now = clock.now().toUtc();

  final KdbxFile file;
  final String sourceTag;
  final _MemoryProtection _protection;
  final int _historyMaxItems;
  final MatchAccuracy _matchAccuracy;
  final DateTime _now;

  final List<ImportIssue> _issues = [];
  bool _controlCharsRemoved = false;
  int _iosAppsDropped = 0;
  int _attachmentBytes = 0;

  KdbxGroup get _root => file.body.rootGroup;

  /// Strips characters XML forbids, remembering whether anything was removed.
  String _text(String s) {
    final cleaned = stripForbiddenXmlChars(s);
    if (cleaned != s) _controlCharsRemoved = true;
    return cleaned;
  }

  void addItem(ImportedItem item) {
    final p = _prepare(item);
    final group = _groupFor(_groupPathOf(item));

    final entry = KdbxEntry.create(file, group);
    group.addEntry(entry);
    _apply(entry, p, password: p.password);
    for (final attachment in p.attachments) {
      _attachmentBytes += attachment.bytes.length;
      final name = _text(attachment.name).trim();
      entry.createBinary(isProtected: false, name: name.isEmpty ? 'attachment' : name, bytes: attachment.bytes);
    }
    for (final file in p.keyFiles) {
      _attachmentBytes += file.bytes.length;
      entry.createBinary(isProtected: file.protected, name: file.name, bytes: file.bytes);
    }

    // KeePassXC holds one passkey per entry, so the first stays here and each further one gets its own entry.
    if (item.passkeys.isNotEmpty) {
      _writePasskey(entry, item.passkeys.first);
      for (var i = 1; i < item.passkeys.length; i++) {
        final extra = KdbxEntry.create(file, group);
        group.addEntry(extra);
        final copy = p.forPasskeyEntry(i + 1);
        _apply(extra, copy, password: null);
        _writePasskey(extra, item.passkeys[i]);
        _setTimes(extra, copy.created, copy.modified, _now);
      }
    }

    // History copies are built like the entry, so they need the same fields, but they are not added to the group.
    // Each new entry starts with a snapshot of its own state in `history`; that is cleared before the real list is set.
    final history = <KdbxEntry>[];
    for (final past in p.history) {
      final copy = KdbxEntry.create(file, group, isHistoryEntry: true);
      _apply(copy, p, password: past.password);
      copy.history.clear();
      _setTimes(copy, p.created, past.time, past.time);
      history.add(copy);
    }
    entry.history.clear();
    entry.history.addAll(history);
    _setTimes(entry, p.created, p.modified, _now);
  }

  /// Trimmed segments; blank ones are dropped.
  List<String> _groupPathOf(ImportedItem item) =>
      item.groupPath.map((s) => _text(s).trim()).where((s) => s.isNotEmpty).toList();

  /// Finds or creates the nested groups for [path] under the root. Empty path is the root.
  KdbxGroup _groupFor(List<String> path) {
    var group = _root;
    for (final name in path) {
      final existing = group.groups.values.where((g) => g.name.get() == name).firstOrNull;
      if (existing != null) {
        group = existing;
      } else {
        final created = KdbxGroup.create(ctx: file.ctx, parent: group, name: name);
        group.addGroup(created);
        group = created;
      }
    }
    return group;
  }

  _Prepared _prepare(ImportedItem item) {
    final username = _text(item.username ?? '');
    final urls = mapUrls(item.urls.map(_text));
    final primary = urls.primary;
    final host = primary == null ? null : hostOf(primary);
    _iosAppsDropped += urls.iosAppsDropped;

    final packages = _unique([...item.androidPackages.map(_text), ...urls.androidPackages]);
    final rawTitle = _text(item.title);
    final String title;
    if (rawTitle.trim().isNotEmpty) {
      title = rawTitle;
    } else if (host != null) {
      title = host;
    } else if (packages.isNotEmpty) {
      title = packages.first;
    } else if (username.trim().isNotEmpty) {
      title = username;
    } else {
      title = '(untitled)';
    }

    final strings = <_Str>[
      _Str(KdbxKeyCommon.TITLE, title, _protection.title),
      if (username.isNotEmpty) _Str(KdbxKeyCommon.USER_NAME, username, _protection.userName),
      if (primary != null && primary.isNotEmpty) _Str(KdbxKeyCommon.URL, primary, _protection.url),
    ];

    final notesText = item.notes == null ? '' : normaliseLineEndings(_text(item.notes!));
    if (notesText.isNotEmpty) strings.add(_Str(KdbxKeyCommon.NOTES, notesText, _protection.notes));

    final usedNames = {for (final name in _standardFieldNames) name.toLowerCase()};
    String? sshPrivateKey;
    final rawOtp = item.otp == null ? '' : _text(item.otp!);
    if (rawOtp.trim().isNotEmpty) {
      final otp = normaliseOtp(rawOtp, issuer: title, account: username, fallbackHost: host);
      if (otp.uri != null) {
        strings.add(_Str(KdbxKeyCommon.OTP, otp.uri!, true));
      } else {
        final code = otp.issueCode ?? ImportIssueCodes.otpNotRecognised;
        // The raw value is kept, but it is a secret, so it never goes into the issue.
        _issues.add(ImportIssue(code, detail: item.sourceId));
        final name = _allocateName(_unrecognisedOtpField, usedNames);
        strings.add(_Str(KdbxKey(name), otp.unrecognised ?? rawOtp, true));
      }
    }

    for (final field in item.fields) {
      final value = _text(field.value);
      if (value.trim().isEmpty) continue;
      final name = _allocateName(_text(field.name).trim(), usedNames);
      final protected = field.protected || _looksSecret(name);
      strings.add(_Str(KdbxKey(name), value, protected));
      if (item.kind == ImportItemKind.sshKey && sshPrivateKey == null && _isPrivateKeyField(field.name)) {
        sshPrivateKey = value;
      }
    }

    final modified = item.modified?.toUtc() ?? _now;
    final password = item.password == null ? null : _text(item.password!);
    final realm = item.httpRealm == null ? null : _text(item.httpRealm!);
    return _Prepared(
      title: title,
      strings: strings,
      password: (password == null || password.isEmpty) ? null : password,
      realm: (realm == null || realm.trim().isEmpty) ? null : realm,
      includeUrls: urls.extra,
      androidPackages: packages,
      icon: _iconFor(item.kind),
      tags: _tagsFor(item),
      created: item.created?.toUtc() ?? _now,
      modified: modified,
      history: _historyOf(item, modified),
      attachments: item.attachments,
      keyFiles: sshPrivateKey == null
          ? const []
          : _keeAgentFiles(item, sshPrivateKey, {for (final a in item.attachments) _text(a.name).trim().toLowerCase()}),
    );
  }

  /// The KeeAgent form of the private key of an sshKey item: the key file (`id_<type>`), its public key
  /// (`id_<type>.pub`) and the `KeeAgent.settings` that point at the key. The entry is offered to the agent only once
  /// the user allows it, so `AllowUseOfSshKey` is false.
  ///
  /// Only keys that parse without a passphrase and without asynchronous work are converted (Bitwarden and 1Password
  /// export OpenSSH keys, which always parse this way). Anything else keeps the string field only and adds an issue.
  /// [takenNames] are the attachment names already on the item, lower case.
  List<_Binary> _keeAgentFiles(ImportedItem item, String privateKeyText, Set<String> takenNames) {
    final bytes = Uint8List.fromList(utf8.encode(privateKeyText));
    final parsed = parseSshKeyFile(bytes);
    if (parsed is! SshKeyParsed) {
      _issues.add(ImportIssue(ImportIssueCodes.sshKeyNotConverted, detail: item.sourceId));
      return const [];
    }
    final key = parsed.key;
    try {
      final typeName = _keeAgentKeyTypeName(key.type);
      if (typeName == null) {
        _issues.add(ImportIssue(ImportIssueCodes.sshKeyNotConverted, detail: item.sourceId));
        return const [];
      }
      final name = 'id_$typeName';
      final publicName = '$name.pub';
      if ({
        name,
        publicName,
        keeAgentSettingsAttachmentName.toLowerCase(),
      }.any((n) => takenNames.contains(n.toLowerCase()))) {
        _issues.add(ImportIssue(ImportIssueCodes.sshKeyNotConverted, detail: item.sourceId));
        return const [];
      }
      // An OpenSSH file is kept exactly as the source wrote it. Other formats are written as unencrypted OpenSSH.
      final keyFile = parsed.format == SshKeyFileFormat.openssh ? bytes : writeOpenSshPrivateKey(key);
      final publicKeyFile = Uint8List.fromList(utf8.encode('${key.publicKey.authorizedKeysLine()}\n'));
      final settings = KeeAgentSettings(
        location: KeeAgentLocation(selectedType: KeeAgentLocationType.attachment, attachmentName: name),
      ).toBytes();
      return [
        _Binary(name, keyFile, protected: true),
        _Binary(publicName, publicKeyFile, protected: false),
        _Binary(keeAgentSettingsAttachmentName, settings, protected: false),
      ];
    } finally {
      key.wipe();
    }
  }

  /// True for the field that holds an sshKey item's private key. Parsers name it "Private key" (Bitwarden) or after the
  /// 1Password field title, which contains the same words.
  bool _isPrivateKeyField(String name) => name.toLowerCase().contains('private key');

  /// Sets everything except the times. Each call to a setter modifies the entry, which resets
  /// `lastModificationTime`, so the times are set last by the caller.
  void _apply(KdbxEntry entry, _Prepared p, {String? password}) {
    for (final s in p.strings) {
      entry.setString(s.key, s.protected ? ProtectedValue.fromString(s.value) : PlainValue(s.value));
    }
    if (password != null && password.isNotEmpty) {
      entry.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString(password));
    }
    // KeePassRPC's default config supplies the UserName and Password fields (the Kee addon cannot fill without them)
    // and the password authentication method. The URL matcher stays as this importer writes it.
    final settings = BrowserEntrySettings.defaultFor(_matchAccuracy)
      ..matcherConfigs = [EntryMatcherConfig.forDefaultUrlMatchBehaviour(_matchAccuracy)]
      ..includeUrls = <Pattern>[...p.includeUrls]
      ..realm = p.realm;
    entry.browserSettings = settings;
    if (p.androidPackages.isNotEmpty) {
      entry.androidPackageNames = p.androidPackages;
    }
    entry.icon.set(p.icon);
    if (p.tags.isNotEmpty) {
      entry.tags.set(p.tags);
    }
  }

  /// KeePassXC's passkey attributes. Empty values are skipped. The names are exact, so a custom field with the same
  /// name from the source is overwritten (custom fields are written first, see [_apply]).
  void _writePasskey(KdbxEntry entry, ImportedPasskey passkey) {
    void put(String name, String? value, {required bool protected}) {
      final text = value == null ? '' : _text(value);
      if (text.trim().isEmpty) return;
      entry.setString(KdbxKey(name), protected ? ProtectedValue.fromString(text) : PlainValue(text));
    }

    put('KPEX_PASSKEY_USERNAME', passkey.username, protected: false);
    put('KPEX_PASSKEY_CREDENTIAL_ID', passkey.credentialId, protected: true);
    put('KPEX_PASSKEY_PRIVATE_KEY_PEM', passkey.privateKeyPem, protected: true);
    put('KPEX_PASSKEY_RELYING_PARTY', passkey.relyingParty, protected: false);
    put('KPEX_PASSKEY_USER_HANDLE', passkey.userHandle, protected: true);
  }

  void _setTimes(KdbxEntry entry, DateTime created, DateTime modified, DateTime accessed) {
    entry.times.creationTime.set(created);
    entry.times.lastModificationTime.set(modified);
    entry.times.lastAccessTime.set(accessed);
  }

  /// Oldest first. Items without times, or with some missing, keep the order the source gave.
  List<_Past> _historyOf(ImportedItem item, DateTime modified) {
    final indexed = [for (var i = 0; i < item.passwordHistory.length; i++) MapEntry(i, item.passwordHistory[i])];
    if (indexed.isNotEmpty && indexed.every((e) => e.value.time != null)) {
      indexed.sort((a, b) {
        final byTime = a.value.time!.compareTo(b.value.time!);
        return byTime != 0 ? byTime : a.key.compareTo(b.key);
      });
    }
    var past = [for (final e in indexed) _Past(_text(e.value.password), (e.value.time ?? modified).toUtc())];
    if (_historyMaxItems > 0 && past.length > _historyMaxItems) {
      past = past.sublist(past.length - _historyMaxItems);
    }
    return past;
  }

  List<String> _tagsFor(ImportedItem item) {
    final out = <String>[];
    void add(String raw) {
      final tag = _text(raw).replaceAll(_tagSeparators, ' ').trim();
      if (tag.isNotEmpty && !out.contains(tag)) out.add(tag);
    }

    item.tags.forEach(add);
    if (item.passkeys.isNotEmpty) add(_passkeyTag);
    if (item.favourite) add('Favourite');
    if (item.archived) add('Archived');
    add(sourceTag);
    return out;
  }

  /// Returns [name], or [name] with the smallest ` (n)` suffix that is not used. KDBX keys are case-insensitive,
  /// so the comparison is too; otherwise a field called `password` would overwrite the Password.
  String _allocateName(String name, Set<String> usedLower) {
    final root = name.isEmpty ? 'Field' : name;
    if (usedLower.add(root.toLowerCase())) return root;
    for (var i = 2; ; i++) {
      final candidate = '$root ($i)';
      if (usedLower.add(candidate.toLowerCase())) return candidate;
    }
  }

  bool _looksSecret(String name) {
    final lower = name.toLowerCase();
    return _secretFieldWords.any(lower.contains);
  }

  KdbxIcon _iconFor(ImportItemKind kind) {
    switch (kind) {
      case ImportItemKind.login:
      case ImportItemKind.other:
        return KdbxIcon.Key;
      case ImportItemKind.note:
        return KdbxIcon.Note;
      case ImportItemKind.card:
      case ImportItemKind.bankAccount:
        return KdbxIcon.Money;
      case ImportItemKind.identity:
        return KdbxIcon.Identity;
      case ImportItemKind.sshKey:
        return KdbxIcon.TerminalEncrypted;
      case ImportItemKind.wifi:
        return KdbxIcon.NetworkServer;
      case ImportItemKind.document:
        return KdbxIcon.Package;
    }
  }

  /// File-level warnings, added once per batch.
  List<ImportIssue> finish() {
    if (_controlCharsRemoved) {
      _issues.add(const ImportIssue(ImportIssueCodes.controlCharsRemoved));
    }
    if (_iosAppsDropped > 0) {
      _issues.add(ImportIssue(ImportIssueCodes.iosAppDropped, detail: '$_iosAppsDropped'));
    }
    if (_attachmentBytes > _attachmentWarningBytes) {
      _issues.add(ImportIssue(ImportIssueCodes.largeAttachments, detail: '$_attachmentBytes'));
    }
    return _issues;
  }
}

/// The part of a KeeAgent attachment name after `id_`, for a supported key type. Null for anything else.
String? _keeAgentKeyTypeName(SshKeyType type) => switch (type) {
  SshKeyType.ed25519 => 'ed25519',
  SshKeyType.rsa => 'rsa',
  SshKeyType.ecdsaP256 || SshKeyType.ecdsaP384 || SshKeyType.ecdsaP521 => 'ecdsa',
  _ => null,
};

List<String> _unique(Iterable<String> values) {
  final out = <String>[];
  for (final value in values) {
    final trimmed = value.trim();
    if (trimmed.isNotEmpty && !out.contains(trimmed)) out.add(trimmed);
  }
  return out;
}
