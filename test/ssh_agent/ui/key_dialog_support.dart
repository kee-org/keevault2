// Shared test support for the key dialogs of the entry editor (generate, import, export): a fake file saver and picker,
// the entry and section harness, and helpers to drive the dialogs.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/files/file_exporter.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/kee_clipboard.dart';
import 'package:keevault/model/entry.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/keeagent/ssh_key_entry.dart';
import 'package:keevault/widgets/ssh_agent/entry_ssh_section.dart';
import 'package:keevault/widgets/ssh_agent/import_key.dart';
import 'package:material_ui/material_ui.dart';

/// Records what was saved instead of showing a save dialog.
class FakeFileExporter implements FileExporter {
  final List<({String fileName, Uint8List data, String mimeType})> saved = [];

  /// Returned from [saveFile]: null simulates a cancelled save.
  bool cancel = false;

  @override
  bool get isDownload => false;

  @override
  Future<String?> saveFile({
    required String fileName,
    required Uint8List data,
    String mimeType = 'application/octet-stream',
  }) async {
    if (cancel) return null;
    saved.add((fileName: fileName, data: data, mimeType: mimeType));
    return fileName;
  }
}

/// Returns a fixed file instead of showing the picker.
class FakeSshKeyFilePicker implements SshKeyFilePicker {
  FakeSshKeyFilePicker(this.file);

  final PickedKeyFile? file;

  @override
  Future<PickedKeyFile?> pick() async => file;
}

class FakeClipboard implements ClipboardBackend {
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

/// Installs the fakes and restores the originals after each test.
void installKeyDialogFakes({required FakeFileExporter exporter, required FakeClipboard clipboard}) {
  final originalExporter = FileExporter.instance;
  final originalPicker = SshKeyFilePicker.instance;
  final originalClipboard = KeeClipboard.backend;
  FileExporter.instance = exporter;
  KeeClipboard.backend = clipboard;
  SshKeyFilePicker.instance = FakeSshKeyFilePicker(null);
  _restore = () {
    FileExporter.instance = originalExporter;
    SshKeyFilePicker.instance = originalPicker;
    KeeClipboard.backend = originalClipboard;
  };
}

void Function() _restore = () {};

/// Puts the fakes back. Call from tearDown.
void restoreKeyDialogFakes() => _restore();

/// Makes [FakeSshKeyFilePicker] return [file] when the import dialog asks for a file.
void pickKeyFile(PickedKeyFile? file) => SshKeyFilePicker.instance = FakeSshKeyFilePicker(file);

KdbxFile keyTestFile() =>
    KdbxFormat().create(Credentials(ProtectedValue.fromString('pw')), 'key dialog test', header: KdbxHeader.createV3());

/// An entry titled [title] with the Password field [password] and [attachments] (stored protected).
KdbxEntry keyTestEntry(
  KdbxFile file, {
  String title = 'Example',
  String password = '',
  Map<String, Uint8List> attachments = const {},
  KeeAgentSettings? settings,
}) {
  final entry = KdbxEntry.create(file, file.body.rootGroup);
  entry.setString(KdbxKeyCommon.TITLE, PlainValue(title));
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

Uint8List vectorBytes(String name) => File('test/ssh_agent/vectors/$name').readAsBytesSync();

String vectorText(String name) => File('test/ssh_agent/vectors/$name').readAsStringSync();

/// The key settings that point at [attachmentName] and allow the agent to use it.
const keyAllowedSettings = KeeAgentSettings(
  allowUseOfSshKey: true,
  location: KeeAgentLocation(selectedType: KeeAgentLocationType.attachment, attachmentName: 'id_ed25519'),
);

/// The section, as the entry editor shows it, around [cubit].
Widget keySectionPage(EntryCubit cubit) => MaterialApp(
  localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
  supportedLocales: S.supportedLocales,
  home: Scaffold(
    body: SingleChildScrollView(
      child: BlocProvider.value(value: cubit, child: const EntrySshSectionWidget()),
    ),
  ),
);

S strings(WidgetTester tester) => S.of(tester.element(find.byType(Scaffold).first));

/// Taps [finder] after scrolling it into view. Dialogs are on top, so the last match is taken.
Future<void> tapText(WidgetTester tester, Finder finder) async {
  final target = finder.last;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// Opens the SSH section (its header is the only text until it is open).
Future<void> openKeySection(WidgetTester tester) async {
  await tester.tap(find.text(strings(tester).sshAgentEntryTitle));
  await tester.pumpAndSettle();
}

/// The entry the cubit holds, as an [EditEntryViewModel].
EditEntryViewModel editedEntry(EntryCubit cubit) => (cubit.state as EntryLoaded).entry;

/// Names of the attachments the editor holds now.
List<String> editedAttachmentNames(EntryCubit cubit) => [
  for (final a in editedEntry(cubit).binaryMapEntries) a.key.key,
];

/// Pumps the given number of frames with real time, for work that runs in the background (a key generation, a
/// progress bar that never settles).
Future<void> pumpFrames(WidgetTester tester, {int frames = 20}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Taps [finder] and lets a key generation finish. The generation runs on the real event loop (as it does on device),
/// so the test waits in real time, then pumps the frames that show the result.
///
/// Use it for every tap that starts or continues a key generation, so that the whole chain runs in the real zone.
Future<void> tapInBackground(WidgetTester tester, Finder finder, {Duration wait = const Duration(seconds: 3)}) async {
  await tester.runAsync(() async {
    await tester.tap(finder);
    await Future<void>.delayed(wait);
  });
  await pumpFrames(tester, frames: 10);
}
