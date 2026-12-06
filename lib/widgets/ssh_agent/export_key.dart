// Saves the public key and exports the private key of the entry's SSH key (plan 5B). The private key is written as OpenSSH
// with bcrypt and aes256-ctr, protected by a passphrase the user types twice, or unencrypted after an explicit
// confirmation. Private key bytes never go to the clipboard, and nothing here logs them.
import 'dart:convert';
import 'dart:typed_data';

import 'package:keevault/files/file_exporter.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/ssh_agent/keys/key_file.dart';
import 'package:keevault/ssh_agent/keys/openssh_key.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';
import 'package:keevault/widgets/dialog_utils.dart';
import 'package:keevault/widgets/ssh_agent/key_passphrase.dart';
import 'package:material_ui/material_ui.dart';

/// Saves [authorizedKeysLine] (the public key, not secret) as `<keyName>.pub`.
Future<void> savePublicKeyFile(
  BuildContext context, {
  required String keyName,
  required String authorizedKeysLine,
}) async {
  final str = S.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final data = Uint8List.fromList(utf8.encode('$authorizedKeysLine\n'));
  try {
    final saved = await FileExporter.instance.saveFile(fileName: '$keyName.pub', data: data, mimeType: 'text/plain');
    if (saved == null) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(FileExporter.instance.isDownload ? str.downloadStarted : str.exported),
        duration: const Duration(seconds: 3),
      ),
    );
  } on Exception catch (error) {
    l.e('Saving the public key failed (${error.runtimeType})');
    if (context.mounted) {
      await DialogUtils.showErrorDialog(context, str.vaultStatusError, str.sshAgentExportFailed);
    }
  }
}

/// Exports the private key in [keyBytes] as the attachment [keyName]. [entryPassword] (the entry's Password field) is
/// tried first to open the key, and it is the default passphrase for the export.
///
/// When [unencrypted] is false the user types a passphrase twice (the export is written with it). When true, the user
/// confirms first that the key will be saved as plain text.
Future<void> exportPrivateKey(
  BuildContext context, {
  required String keyName,
  required Uint8List keyBytes,
  required String entryPassword,
  required bool unencrypted,
}) async {
  final str = S.of(context);
  if (unencrypted) {
    final confirmed = await DialogUtils.showConfirmDialog(
      context: context,
      params: ConfirmDialogParams(
        title: str.sshAgentExportUnencryptedTitle,
        content: str.sshAgentExportUnencryptedBody,
        positiveButtonText: str.sshAgentExportUnencryptedAction,
        negativeButtonText: str.alertCancel,
      ),
    );
    if (!confirmed || !context.mounted) return;
  }

  final parsed = await readKeyFileAskingPassphrase(context, keyBytes, tryFirst: entryPassword);
  if (parsed == null || !context.mounted) return;
  switch (parsed) {
    case SshKeyParsed(:final key):
      try {
        String? passphrase;
        if (!unencrypted) {
          passphrase = await _askExportPassphrase(context, initial: entryPassword);
          if (passphrase == null || !context.mounted) return;
        }
        await _saveExport(context, keyName: keyName, key: key, passphrase: passphrase);
      } finally {
        key.wipe();
      }
    case SshKeyUnsupportedType() || SshKeyUnsupportedFormat() || SshKeyInvalid() || SshKeyNeedsAsync():
      await DialogUtils.showErrorDialog(context, str.vaultStatusError, str.sshAgentExportFailed);
    case SshKeyNeedsPassphrase() || SshKeyWrongPassphrase():
      // readKeyFileAskingPassphrase only returns once the file has been read
      return;
  }
}

Future<void> _saveExport(
  BuildContext context, {
  required String keyName,
  required SshPrivateKey key,
  required String? passphrase,
}) async {
  final str = S.of(context);
  final messenger = ScaffoldMessenger.of(context);
  try {
    final bytes = writeOpenSshPrivateKey(key, passphrase: passphrase);
    final saved = await FileExporter.instance.saveFile(fileName: keyName, data: bytes);
    if (saved == null) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(FileExporter.instance.isDownload ? str.downloadStarted : str.exported),
        duration: const Duration(seconds: 3),
      ),
    );
  } on Exception catch (error) {
    l.e('Exporting the private key failed (${error.runtimeType})');
    if (context.mounted) {
      await DialogUtils.showErrorDialog(context, str.vaultStatusError, str.sshAgentExportFailed);
    }
  }
}

/// Asks for the export passphrase, twice. Returns null when cancelled. Empty and mismatched entries are refused here, so
/// an export can never be written unencrypted by accident.
Future<String?> _askExportPassphrase(BuildContext context, {required String initial}) => showDialog<String>(
  context: context,
  builder: (context) => _ExportPassphraseDialog(initial: initial),
);

class _ExportPassphraseDialog extends StatefulWidget {
  const _ExportPassphraseDialog({required this.initial});

  final String initial;

  @override
  State<_ExportPassphraseDialog> createState() => _ExportPassphraseDialogState();
}

enum _ExportPassphraseProblem { empty, mismatch }

/// Checks the two passphrase entries of the export dialog. Null when they can be used.
_ExportPassphraseProblem? _checkExportPassphrases(String first, String second) {
  if (first.isEmpty) return _ExportPassphraseProblem.empty;
  if (first != second) return _ExportPassphraseProblem.mismatch;
  return null;
}

class _ExportPassphraseDialogState extends State<_ExportPassphraseDialog> {
  late final TextEditingController _first = TextEditingController(text: widget.initial);
  late final TextEditingController _second = TextEditingController(text: widget.initial);
  _ExportPassphraseProblem? _problem;

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  void _submit() {
    final problem = _checkExportPassphrases(_first.text, _second.text);
    if (problem != null) {
      setState(() => _problem = problem);
      return;
    }
    Navigator.of(context).pop(_first.text);
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    final problemText = switch (_problem) {
      null => null,
      _ExportPassphraseProblem.empty => str.sshAgentExportEmpty,
      _ExportPassphraseProblem.mismatch => str.sshAgentExportMismatch,
    };
    return AlertDialog(
      title: Text(str.sshAgentExportPassphraseTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(str.sshAgentExportPassphraseBody),
          const SizedBox(height: 12),
          TextField(
            controller: _first,
            autofocus: true,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: InputDecoration(labelText: str.sshAgentExportPassphraseLabel),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _second,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: InputDecoration(labelText: str.sshAgentExportRepeatLabel),
            onSubmitted: (_) => _submit(),
          ),
          if (problemText != null)
            Padding(
              padding: const EdgeInsets.only(top: 8.0),
              child: Text(problemText, style: TextStyle(color: theme.colorScheme.error)),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(str.alertCancel)),
        FilledButton(onPressed: _submit, child: Text(str.sshAgentEntryExportPrivateKey)),
      ],
    );
  }
}
