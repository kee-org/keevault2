import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/kee_clipboard.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/keeagent/keevault_ssh_policy.dart';
import 'package:keevault/ssh_agent/keeagent/ssh_key_entry.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/widgets/ssh_agent/entry_ssh_section.dart';
import 'package:material_ui/material_ui.dart';

class _FakeClipboard implements ClipboardBackend {
  String? content;

  @override
  Future<void> clear() async => content = '';

  @override
  Future<String?> readText() async => content;

  @override
  Future<void> writeText(String text) async => content = text;

  @override
  bool get expiresNatively => false;

  @override
  Future<bool?> clearIfUnchanged() async => null;

  @override
  Future<bool> writeSensitive(String text, {Duration? expireAfter}) async {
    content = text;
    return false;
  }
}

KdbxFile _file() => KdbxFormat().create(
  Credentials(ProtectedValue.fromString('pw')),
  'entry ssh section test',
  header: KdbxHeader.createV3(),
);

Uint8List _vector(String name) => File('test/ssh_agent/vectors/openssh/$name').readAsBytesSync();

String _vectorPublicLine(String name) => File('test/ssh_agent/vectors/openssh/$name.pub').readAsStringSync().trim();

/// An entry titled "Example" with [attachments], an optional KeeAgent settings value and an optional Password.
KdbxEntry _entry(
  KdbxFile file, {
  Map<String, Uint8List> attachments = const {},
  KeeAgentSettings? settings,
  String password = '',
}) {
  final entry = KdbxEntry.create(file, file.body.rootGroup);
  entry.setString(KdbxKeyCommon.TITLE, PlainValue('Example'));
  entry.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString(password));
  file.body.rootGroup.addEntry(entry);
  for (final attachment in attachments.entries) {
    entry.createBinary(isProtected: true, name: attachment.key, bytes: attachment.value);
  }
  if (settings != null) {
    SshKeyEntryWriter.setSettings(entry, settings);
  }
  return entry;
}

const _allowed = KeeAgentSettings(
  allowUseOfSshKey: true,
  location: KeeAgentLocation(selectedType: KeeAgentLocationType.attachment, attachmentName: 'id_ed25519'),
);

Widget _page(EntryCubit cubit) => MaterialApp(
  localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
  supportedLocales: S.supportedLocales,
  home: Scaffold(
    body: SingleChildScrollView(
      child: BlocProvider.value(value: cubit, child: EntrySshSectionWidget()),
    ),
  ),
);

/// Scrolls [finder] into view and taps it.
Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Opens the section (its header is the only text until it is open).
Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text(S.of(tester.element(find.byType(Scaffold))).sshAgentEntryTitle));
  await tester.pumpAndSettle();
}

void main() {
  late PlatformCapabilities original;
  late _FakeClipboard clipboard;

  setUp(() {
    original = PlatformCapabilities.current;
    clipboard = _FakeClipboard();
    KeeClipboard.backend = clipboard;
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isLinux: true);
  });

  tearDown(() {
    PlatformCapabilities.current = original;
    KeeClipboard.backend = PlatformClipboardBackend();
  });

  testWidgets('the agent switches are hidden where the platform has no agent', (tester) async {
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWeb: true);
    final file = _file();
    final entry = _entry(file, attachments: {'id_ed25519': _vector('ed25519-256_plain')}, settings: _allowed);
    final cubit = EntryCubit()..startEditing(entry);
    await tester.pumpWidget(_page(cubit));
    await _open(tester);
    final str = S.of(tester.element(find.byType(Scaffold)));

    expect(find.text(str.sshAgentEntryAllowUse), findsNothing);
    expect(find.text(str.sshAgentEntryOfferAutomatically), findsNothing);
    expect(find.text(str.sshAgentEntryAllowForwarded), findsNothing);
    // The key itself is still shown on every platform
    expect(find.textContaining(str.sshAgentEntryFingerprint), findsOneWidget);

    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isLinux: true);
    await tester.pumpWidget(_page(cubit));
    await tester.pumpAndSettle();
    expect(find.text(str.sshAgentEntryAllowUse), findsOneWidget);
    expect(find.text(str.sshAgentEntryOfferAutomatically), findsOneWidget);
    expect(find.text(str.sshAgentEntryAllowForwarded), findsOneWidget);
  });

  testWidgets('shows the SHA-256 fingerprint of an unencrypted key that has no .pub sibling', (tester) async {
    final file = _file();
    final entry = _entry(file, attachments: {'id_ed25519': _vector('ed25519-256_plain')}, settings: _allowed);
    final cubit = EntryCubit()..startEditing(entry);
    final expected = SshPublicKey.parseAuthorizedKeysLine(_vectorPublicLine('ed25519-256_plain')).fingerprintSha256();

    await tester.pumpWidget(_page(cubit));
    await _open(tester);

    expect(find.text('Fingerprint (SHA-256): $expected'), findsOneWidget);
  });

  testWidgets('copy public key puts the authorized_keys line on the clipboard', (tester) async {
    final file = _file();
    final entry = _entry(file, attachments: {'id_ed25519': _vector('ed25519-256_plain')}, settings: _allowed);
    final cubit = EntryCubit()..startEditing(entry);
    await tester.pumpWidget(_page(cubit));
    await _open(tester);
    final str = S.of(tester.element(find.byType(Scaffold)));

    await _tap(tester, find.text(str.sshAgentEntryCopyPublicKey));

    expect(clipboard.content, _vectorPublicLine('ed25519-256_plain'));
  });

  testWidgets('an encrypted key without a passphrase says so', (tester) async {
    final file = _file();
    final entry = _entry(file, attachments: {'id_ed25519': _vector('ed25519-256_aes256-ctr')}, settings: _allowed);
    final cubit = EntryCubit()..startEditing(entry);
    await tester.pumpWidget(_page(cubit));
    await _open(tester);
    final str = S.of(tester.element(find.byType(Scaffold)));

    expect(find.text(str.sshAgentEntryNeedsPassphrase), findsOneWidget);
    // Without a readable key there is no public key to copy
    expect(find.text(str.sshAgentEntryCopyPublicKey), findsNothing);
  });

  testWidgets('choosing an attachment of the entry as the key enables it in the edit model', (tester) async {
    final file = _file();
    final entry = _entry(file, attachments: {'id_ed25519': _vector('ed25519-256_plain')});
    final cubit = EntryCubit()..startEditing(entry);
    await tester.pumpWidget(_page(cubit));
    await _open(tester);
    final str = S.of(tester.element(find.byType(Scaffold)));
    expect(find.text(str.sshAgentEntryNoKey), findsOneWidget);

    await _tap(tester, find.text(str.sshAgentEntryUseKey));
    await _tap(tester, find.text(str.sshAgentEntryUseAttachment));

    final draft = (cubit.state as EntryLoaded).entry.ssh;
    expect(draft.settings?.allowUseOfSshKey, isTrue);
    expect(draft.settings?.location.attachmentName, 'id_ed25519');
    expect(draft.changed, isTrue);
    // Nothing is written to the entry until it is committed
    expect(entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName)), isNull);
  });

  testWidgets('stop using as SSH key sets AllowUseOfSshKey to false in the edit model', (tester) async {
    final file = _file();
    final entry = _entry(file, attachments: {'id_ed25519': _vector('ed25519-256_plain')}, settings: _allowed);
    final cubit = EntryCubit()..startEditing(entry);
    await tester.pumpWidget(_page(cubit));
    await _open(tester);
    final str = S.of(tester.element(find.byType(Scaffold)));

    await _tap(tester, find.text(str.sshAgentEntryStopUsing));

    final settings = (cubit.state as EntryLoaded).entry.ssh.settings!;
    expect(settings.allowUseOfSshKey, isFalse);
    expect(settings.location.attachmentName, 'id_ed25519');
  });

  testWidgets('the policy switch writes the Kee Vault policy in the edit model', (tester) async {
    final file = _file();
    final entry = _entry(file, attachments: {'id_ed25519': _vector('ed25519-256_plain')}, settings: _allowed);
    final cubit = EntryCubit()..startEditing(entry);
    await tester.pumpWidget(_page(cubit));
    await _open(tester);
    final str = S.of(tester.element(find.byType(Scaffold)));

    await _tap(tester, find.text(str.sshAgentEntryAllowForwarded));

    final policy = (cubit.state as EntryLoaded).entry.ssh.policy;
    expect(policy.allowForwarded, isTrue);
    expect(policy.use, KeeVaultSshPolicy.defaults.use);
  });

  testWidgets('the advanced switch for other requests writes allowOther, and its warning shows when opened', (
    tester,
  ) async {
    final file = _file();
    final entry = _entry(file, attachments: {'id_ed25519': _vector('ed25519-256_plain')}, settings: _allowed);
    final cubit = EntryCubit()..startEditing(entry);
    await tester.pumpWidget(_page(cubit));
    await _open(tester);
    final str = S.of(tester.element(find.byType(Scaffold)));

    await _tap(tester, find.text(str.sshAgentEntryAdvanced));
    expect(find.text(str.sshAgentEntryAllowOtherWarning), findsOneWidget);
    expect((cubit.state as EntryLoaded).entry.ssh.policy.allowOther, isFalse);

    await _tap(tester, find.text(str.sshAgentEntryAllowOther));

    final policy = (cubit.state as EntryLoaded).entry.ssh.policy;
    expect(policy.allowOther, isTrue);
    expect(policy.allowForwarded, KeeVaultSshPolicy.defaults.allowForwarded, reason: 'other switches are kept');
  });

  testWidgets('the forwarded switch says what it allows', (tester) async {
    final file = _file();
    final entry = _entry(file, attachments: {'id_ed25519': _vector('ed25519-256_plain')}, settings: _allowed);
    final cubit = EntryCubit()..startEditing(entry);
    await tester.pumpWidget(_page(cubit));
    await _open(tester);
    final str = S.of(tester.element(find.byType(Scaffold)));

    expect(find.text(str.sshAgentEntryAllowForwardedHint), findsOneWidget);
  });

  testWidgets('destination constraints are listed read only, with fingerprints and CA marked', (tester) async {
    final file = _file();
    final publicLine = _vectorPublicLine('ed25519-256_plain');
    final expected = SshPublicKey.parseAuthorizedKeysLine(publicLine).fingerprintSha256();
    final settings = KeeAgentSettings(
      allowUseOfSshKey: true,
      location: const KeeAgentLocation(selectedType: KeeAgentLocationType.attachment, attachmentName: 'id_ed25519'),
      destinationConstraints: [
        KeeAgentDestinationConstraint(
          toUser: 'alice',
          toHost: 'host.example',
          toHostKeys: [KeeAgentHostKey(hostKey: publicLine)],
        ),
        KeeAgentDestinationConstraint(
          toHostKeys: [KeeAgentHostKey(hostKey: publicLine, isCA: true)],
          fromHost: 'jump.example',
        ),
        KeeAgentDestinationConstraint(toHostKeys: [KeeAgentHostKey(hostKey: 'not a key')]),
      ],
    );
    final entry = _entry(file, attachments: {'id_ed25519': _vector('ed25519-256_plain')}, settings: settings);
    final cubit = EntryCubit()..startEditing(entry);
    await tester.pumpWidget(_page(cubit));
    await _open(tester);
    final str = S.of(tester.element(find.byType(Scaffold)));

    expect(find.text(str.sshAgentEntryConstraintsTitle), findsOneWidget);
    expect(find.text('To user: alice'), findsOneWidget);
    expect(find.text('To host: host.example'), findsOneWidget);
    expect(find.text('To host key: $expected'), findsOneWidget);
    expect(find.text('From host: jump.example'), findsOneWidget);
    expect(find.text('To host key: $expected (CA)'), findsOneWidget);
    expect(find.text(str.sshAgentEntryConstraints(3)), findsOneWidget);
    expect(find.text('To host key: ${str.sshAgentEntryHostKeyUnreadable}'), findsOneWidget);
    // Read only: the constraints have no controls. The host names field is the only TextField in the section.
    expect(find.byType(TextField), findsOneWidget);
  });
}
