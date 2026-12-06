// Builders and fakes for the SSH agent app tests (registry, port adapter). The vault is a real in-memory KdbxFile, the
// keys come from test/ssh_agent/vectors (test passphrase "correct horse"), and the port is a fake that the test drives
// through its own signal stream.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:kdbx/kdbx.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/keeagent/keevault_ssh_policy.dart';
import 'package:keevault/ssh_agent/keeagent/ssh_key_entry.dart';
import 'package:keevault/ssh_agent/service/vault_port.dart';

const String testPassphrase = 'correct horse';
const String _vectors = 'test/ssh_agent/vectors';

/// The bytes of a file in test/ssh_agent/vectors.
Uint8List vectorBytes(String name) => File('$_vectors/$name').readAsBytesSync();

/// The SHA-256 fingerprint `ssh-keygen -lf` reported for a vector, from the manifest.
String vectorFingerprint(String name) {
  final files = (jsonDecode(File('$_vectors/manifest.json').readAsStringSync())['files'] as List)
      .cast<Map<String, dynamic>>();
  return files.firstWhere((f) => f['file'] == name)['fingerprint'] as String;
}

/// An in-memory vault, with nothing in it but its root group.
KdbxFile memoryVault() => KdbxFormat().create(
  Credentials(ProtectedValue.fromString('pw')),
  'agent test vault',
  header: KdbxHeader.createV3(),
);

/// Settings for a key entry that is offered and allowed, with the key attachment named [attachmentName].
KeeAgentSettings keySettings(
  String attachmentName, {
  bool allowed = true,
  bool addAtOpen = true,
  bool lifetime = false,
  int lifetimeSeconds = 60,
  bool destinationConstraint = false,
}) => KeeAgentSettings(
  allowUseOfSshKey: allowed,
  addAtDatabaseOpen: addAtOpen,
  useLifetimeConstraintWhenAdding: lifetime,
  lifetimeConstraintDuration: lifetimeSeconds,
  location: KeeAgentLocation(selectedType: KeeAgentLocationType.attachment, attachmentName: attachmentName),
);

/// Adds a KeeAgent key entry to [file]. [publicKeyFile] is the sibling `<name>.pub` (or `<name>-cert.pub` when
/// [certificate] is set), when there is one. [passphrase] goes in the Password field. [order] is the policy order.
KdbxEntry addKeyEntry(
  KdbxFile file, {
  required String title,
  required String keyFile,
  required Uint8List keyBytes,
  KeeAgentSettings? settings,
  String? passphrase,
  Uint8List? publicKeyFile,
  bool certificate = false,
  int order = 0,
  KdbxGroup? parent,
}) {
  final attachment = keyFile;
  final group = parent ?? file.body.rootGroup;
  final entry = KdbxEntry.create(file, group)
    ..setString(KdbxKeyCommon.TITLE, PlainValue(title))
    ..setString(KdbxKeyCommon.USER_NAME, PlainValue('alice'));
  group.addEntry(entry);
  if (passphrase != null) entry.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString(passphrase));
  SshKeyEntryWriter.setSettings(entry, settings ?? keySettings(attachment));
  SshKeyEntryWriter.setKeyAttachment(entry, attachment, keyBytes);
  if (publicKeyFile != null) {
    entry.createBinary(
      isProtected: false,
      name: certificate ? '$attachment-cert.pub' : '$attachment.pub',
      bytes: publicKeyFile,
    );
  }
  SshKeyEntryWriter.setPolicy(entry, KeeVaultSshPolicy(order: order));
  return entry;
}

/// The vault port for tests. The test emits the vault edges with [opened], [closed] and [saved], which keeps the
/// [file] in step with the open state, as the cubit does.
class FakeSshAgentVaultPort implements SshAgentVaultPort {
  FakeSshAgentVaultPort(this.file, {bool open = true}) : _isOpen = open;

  /// The vault the port serves. Tests change it to simulate an edit on another device before a [saved] edge.
  final KdbxFile file;

  bool _isOpen;
  final StreamController<SshAgentVaultSignal> _signals = StreamController<SshAgentVaultSignal>.broadcast(sync: true);

  int uiUnlockRequests = 0;
  int uiFocusRequests = 0;
  final List<String> openedEntries = [];

  @override
  KdbxFile? get openFile => _isOpen ? file : null;

  @override
  bool get isOpen => _isOpen;

  @override
  Stream<SshAgentVaultSignal> get signals => _signals.stream;

  /// The vault is unlocked: the [SshAgentVaultSignal.opened] edge.
  void open() {
    _isOpen = true;
    _signals.add(SshAgentVaultSignal.opened);
  }

  /// The vault is locked: the [SshAgentVaultSignal.closed] edge.
  void close() {
    _isOpen = false;
    _signals.add(SshAgentVaultSignal.closed);
  }

  /// The vault was saved, possibly with changes from another device: the [SshAgentVaultSignal.saved] edge.
  void save() => _signals.add(SshAgentVaultSignal.saved);

  @override
  void requestUnlock() => uiUnlockRequests++;

  @override
  void focusApp() => uiFocusRequests++;

  @override
  void openEntry(String uuid) => openedEntries.add(uuid);

  @override
  Future<T> applyChange<T>(T Function(KdbxFile file) change, {String? entryUuid}) async {
    if (!_isOpen) throw const SshAgentWriteException('No database is open.');
    return change(file);
  }

  void dispose() => unawaited(_signals.close());
}
