// Imports a key file into the entry being edited (plan 5B). Any supported format is read, with its passphrase asked for
// when it needs one. An OpenSSH key that KeePassXC, Strongbox and KeeAgent already read (unencrypted, or bcrypt with
// aes256-ctr) is attached as it is. Other formats (PPK, PKCS#8, PEM, AEAD-encrypted OpenSSH) can be converted to that
// profile, protected with the entry's Password, and the original is kept unless the user removes it.
//
// Every attachment goes through the editor's EntryCubit, so it is written on the entry's normal save.
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/ssh_agent/keeagent/ssh_key_entry_builder.dart';
import 'package:keevault/ssh_agent/keys/key_file.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';
import 'package:keevault/widgets/dialog_utils.dart';
import 'package:keevault/widgets/ssh_agent/key_passphrase.dart';
import 'package:material_ui/material_ui.dart';

/// A key file the user picked.
class PickedKeyFile {
  const PickedKeyFile(this.name, this.bytes);

  final String name;
  final Uint8List bytes;
}

/// Lets the user pick a key file. Replace [instance] in tests to supply bytes without a picker.
abstract class SshKeyFilePicker {
  static SshKeyFilePicker instance = const FilePickerSshKeyFilePicker();

  /// Returns the picked file, or null when the user cancelled.
  Future<PickedKeyFile?> pick();
}

class FilePickerSshKeyFilePicker implements SshKeyFilePicker {
  const FilePickerSshKeyFilePicker();

  @override
  Future<PickedKeyFile?> pick() async {
    final result = await FilePicker.pickFile(type: FileType.any);
    if (result == null) return null;
    try {
      final bytes = await result.readAsBytes();
      return PickedKeyFile(result.name, bytes);
    } finally {
      // Android and iOS pickers copy the file into the app cache; remove the copy once it has been read
      await FilePicker.clearTemporaryFiles();
    }
  }
}

/// The cipher and KDF names of an OpenSSH key file (`none` and `none` for an unencrypted one), read from its header.
/// No passphrase is needed. Null when the bytes are not an `openssh-key-v1` file.
({String cipher, String kdf})? openSshCipherAndKdf(Uint8List fileBytes) {
  const begin = '-----BEGIN OPENSSH PRIVATE KEY-----';
  const end = '-----END OPENSSH PRIVATE KEY-----';
  final text = latin1.decode(fileBytes);
  final start = text.indexOf(begin);
  final stop = text.indexOf(end);
  if (start < 0 || stop < start) return null;
  try {
    final blob = base64.decode(text.substring(start + begin.length, stop).replaceAll(RegExp(r'\s'), ''));
    final magic = utf8.encode('openssh-key-v1\u0000');
    if (blob.length < magic.length || !_startsWith(blob, magic)) return null;
    final reader = SshReader(Uint8List.fromList(blob));
    reader.readBytes(magic.length);
    final cipher = reader.readStringUtf8();
    final kdf = reader.readStringUtf8();
    return (cipher: cipher, kdf: kdf);
  } on FormatException {
    return null;
  } on SshWireException {
    return null;
  }
}

bool _startsWith(List<int> bytes, List<int> prefix) {
  for (var i = 0; i < prefix.length; i++) {
    if (bytes[i] != prefix[i]) return false;
  }
  return true;
}

/// Whether the file is already in a profile that KeePassXC, Strongbox and KeeAgent read as it is: OpenSSH, unencrypted,
/// or bcrypt with aes256-ctr.
bool isAcceptedOpenSshFile(Uint8List fileBytes, SshKeyFileFormat format) {
  if (format != SshKeyFileFormat.openssh) return false;
  final header = openSshCipherAndKdf(fileBytes);
  if (header == null) return false;
  return header.cipher == 'none' || (header.cipher == 'aes256-ctr' && header.kdf == 'bcrypt');
}

/// Imports a key file into the entry of [cubit] and makes it the entry's key. Returns the attachment name of the key the
/// entry now uses, or null when nothing was imported (cancelled, or the file was not usable).
Future<String?> importSshKeyFile(BuildContext context, EntryCubit cubit) async {
  final picked = await SshKeyFilePicker.instance.pick();
  if (picked == null || !context.mounted) return null;
  final result = await readKeyFileAskingPassphrase(context, picked.bytes);
  if (result == null || !context.mounted) return null;
  final str = S.of(context);
  switch (result) {
    case SshKeyParsed(:final key, :final format):
      try {
        return await _importKey(context, cubit, picked, key, format);
      } finally {
        key.wipe();
      }
    case SshKeyUnsupportedType(:final wireName):
      await DialogUtils.showErrorDialog(context, str.vaultStatusError, str.sshAgentImportUnsupportedType(wireName));
      return null;
    case SshKeyUnsupportedFormat() || SshKeyInvalid() || SshKeyNeedsAsync():
      await DialogUtils.showErrorDialog(context, str.vaultStatusError, str.sshAgentImportInvalid);
      return null;
    case SshKeyNeedsPassphrase() || SshKeyWrongPassphrase():
      // readKeyFileAskingPassphrase only returns once the file has been read
      return null;
  }
}

Future<String?> _importKey(
  BuildContext context,
  EntryCubit cubit,
  PickedKeyFile picked,
  SshPrivateKey key,
  SshKeyFileFormat format,
) async {
  final str = S.of(context);
  if (isAcceptedOpenSshFile(picked.bytes, format)) {
    return _attachAsIs(cubit, picked.name, picked.bytes, key);
  }

  final choice = await _askConvert(context);
  if (choice == null || !context.mounted) return null;
  if (!choice.convert) {
    return _attachAsIs(cubit, picked.name, picked.bytes, key);
  }

  final passphrase = await chooseKeyPassphrase(context, cubit, profile: defaultGeneratorProfile(context));
  if (passphrase == null || !context.mounted) return null;
  try {
    // The original goes in first, so the converted names are chosen among every name the entry has now
    if (choice.keepOriginal) {
      cubit.attachFile(fileName: picked.name, bytes: picked.bytes, isProtected: true);
    }
    final built = buildNewSshKeyEntry(
      key,
      passphrase: passphrase,
      existingAttachmentNames: currentAttachmentNames(cubit),
    );
    final privateKey = cubit.attachFile(fileName: built.privateName, bytes: built.privateBytes, isProtected: true);
    cubit.attachFile(fileName: built.publicName, bytes: built.publicBytes);
    cubit.setSshSettings(settingsForNewKey(cubit, privateKey.key));
    return privateKey.key;
  } on Exception catch (error) {
    l.e('SSH key conversion failed (${error.runtimeType})');
    if (context.mounted) {
      await DialogUtils.showErrorDialog(context, str.vaultStatusError, str.sshAgentImportFailed);
    }
    return null;
  }
}

/// Attaches the file as it is (protected), adds a `.pub` when the entry has none, and makes it the entry's key.
String _attachAsIs(EntryCubit cubit, String fileName, Uint8List bytes, SshPrivateKey key) {
  final attached = cubit.attachFile(fileName: fileName, bytes: bytes, isProtected: true);
  final names = currentAttachmentNames(cubit);
  if (!names.contains('${attached.key}.pub') && !names.contains('${attached.key}-cert.pub')) {
    cubit.attachFile(fileName: '${attached.key}.pub', bytes: _publicKeyFile(key));
  }
  cubit.setSshSettings(settingsForNewKey(cubit, attached.key));
  return attached.key;
}

/// One authorized_keys line for [key] (with its comment) and a newline.
Uint8List _publicKeyFile(SshPrivateKey key) {
  final line = SshPublicKey.parseBlob(key.publicKey.blob, comment: key.comment).authorizedKeysLine();
  return Uint8List.fromList(utf8.encode('$line\n'));
}

class _ConvertChoice {
  const _ConvertChoice({required this.convert, required this.keepOriginal});

  final bool convert;
  final bool keepOriginal;
}

/// Asks whether to convert a key that is not in OpenSSH form, and whether to keep the original file. Null when cancelled.
Future<_ConvertChoice?> _askConvert(BuildContext context) =>
    showDialog<_ConvertChoice>(context: context, builder: (context) => const _ConvertDialog());

class _ConvertDialog extends StatefulWidget {
  const _ConvertDialog();

  @override
  State<_ConvertDialog> createState() => _ConvertDialogState();
}

class _ConvertDialogState extends State<_ConvertDialog> {
  bool _convert = true;
  bool _keepOriginal = true;

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return AlertDialog(
      title: Text(str.sshAgentImportConvertTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(str.sshAgentImportConvertBody),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(str.sshAgentImportConvertOption),
            subtitle: Text(str.sshAgentImportConvertHint),
            value: _convert,
            onChanged: (value) => setState(() => _convert = value ?? _convert),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(str.sshAgentImportKeepOriginal),
            value: _keepOriginal,
            onChanged: _convert ? (value) => setState(() => _keepOriginal = value ?? _keepOriginal) : null,
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(str.alertCancel)),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ConvertChoice(convert: _convert, keepOriginal: _keepOriginal)),
          child: Text(str.sshAgentImportAction),
        ),
      ],
    );
  }
}
