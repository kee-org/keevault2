// Shared by the SSH key dialogs of the entry editor (generate, import, export): reading and filling the entry's Password
// field, choosing the passphrase a key is protected with, and asking for the passphrase of a key file.
//
// Passphrases and key bytes are secrets. Nothing here logs them, and the dialogs never show them back to the user.
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/model/entry.dart';
import 'package:keevault/model/password_generator_profile.dart';
import 'package:keevault/password_generation.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/keys/key_file.dart';
import 'package:keevault/widgets/ssh_agent/entry_ssh_key_info.dart';
import 'package:material_ui/material_ui.dart';

/// The Password field of [entry] as the editor holds it. Empty when the entry has no such field.
String entryPassword(EditEntryViewModel entry) =>
    entry.fields.firstWhereOrNull((f) => f.key == KdbxKeyCommon.PASSWORD)?.value.getText() ?? '';

/// The Password field of the entry being edited, or empty.
String currentEntryPassword(EntryCubit cubit) {
  final state = cubit.state;
  return state is EntryLoaded ? entryPassword(state.entry) : '';
}

/// The title of the entry being edited, or empty. Used as the default comment of a new key.
String currentEntryTitle(EntryCubit cubit) {
  final state = cubit.state;
  if (state is! EntryLoaded) return '';
  return state.entry.fields.firstWhereOrNull((f) => f.key == KdbxKeyCommon.TITLE)?.value.getText() ?? '';
}

/// The attachment names of the entry being edited (including KeeAgent.settings), as the editor holds them now.
List<String> currentAttachmentNames(EntryCubit cubit) {
  final state = cubit.state;
  if (state is! EntryLoaded) return const [];
  return [for (final attachment in state.entry.binaryMapEntries) attachment.key.key];
}

/// The attachment bytes with [name], as the editor holds them now, or null.
Uint8List? currentAttachmentBytes(EntryCubit cubit, String name) {
  final state = cubit.state;
  if (state is! EntryLoaded) return null;
  return state.entry.binaryMapEntries.firstWhereOrNull((a) => a.key.key == name)?.value.value;
}

/// The KeeAgent settings of an entry whose key is now the attachment [attachmentName]. The entry's own settings are kept
/// (its destination constraints, its offer-at-open choice and unknown elements), with the key allowed to be used. An
/// entry with no settings gets KeeAgent's defaults, with [addAtDatabaseOpen] (true, as KeeAgent does, unless said).
KeeAgentSettings settingsForNewKey(EntryCubit cubit, String attachmentName, {bool addAtDatabaseOpen = true}) {
  final location = KeeAgentLocation(selectedType: KeeAgentLocationType.attachment, attachmentName: attachmentName);
  final state = cubit.state;
  final existing = state is EntryLoaded ? state.entry.ssh.settings : null;
  if (existing == null) {
    return KeeAgentSettings(allowUseOfSshKey: true, addAtDatabaseOpen: addAtDatabaseOpen, location: location);
  }
  return keeAgentSettingsWith(existing, allowUseOfSshKey: true, location: location);
}

/// Sets the Password field of the entry being edited. Written on commit, like any other field edit.
void setCurrentEntryPassword(EntryCubit cubit, String password) =>
    cubit.updateField(KdbxKeyCommon.PASSWORD, null, value: ProtectedValue.fromString(password));

/// The generator profile new passwords come from: the app's default profile. Falls back to the built-in default when the
/// app has no generator state in this part of the tree (tests, or a context outside the app).
PasswordGeneratorProfile defaultGeneratorProfile(BuildContext context) {
  final provided = context.findAncestorWidgetOfExactType<BlocProvider<GeneratorProfilesCubit>>() != null;
  if (provided) {
    final state = BlocProvider.of<GeneratorProfilesCubit>(context).state;
    if (state is GeneratorProfilesEnabled) return state.current;
  }
  return defaultPasswordGeneratorProfile;
}

enum _EmptyPasswordChoice { generatePassword, storeUnencrypted }

/// The passphrase a new key is protected with, as the entry's Password field has it.
///
/// Returns the passphrase when the Password field is not empty. When it is empty, asks the user to generate a password
/// into the field (from [profile]) or to store the key without a passphrase. Returns '' for "without a passphrase", and
/// null when the user cancelled. The caller must not store a key when the result is null.
Future<String?> chooseKeyPassphrase(
  BuildContext context,
  EntryCubit cubit, {
  required PasswordGeneratorProfile profile,
}) async {
  final password = currentEntryPassword(cubit);
  if (password.isNotEmpty) return password;
  final str = S.of(context);
  final choice = await showDialog<_EmptyPasswordChoice>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(str.sshAgentKeyPasswordEmptyTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(str.sshAgentKeyPasswordEmptyBody),
          const SizedBox(height: 12),
          Text(str.sshAgentKeyUnprotectedWarning, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(str.alertCancel)),
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(_EmptyPasswordChoice.storeUnencrypted),
          child: Text(str.sshAgentKeyStoreUnencrypted),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_EmptyPasswordChoice.generatePassword),
          child: Text(str.sshAgentKeyGeneratePassword),
        ),
      ],
    ),
  );
  switch (choice) {
    case null:
      return null;
    case _EmptyPasswordChoice.storeUnencrypted:
      return '';
    case _EmptyPasswordChoice.generatePassword:
      final generated = generatePasswordForProfile(profile);
      if (generated.isEmpty) return null;
      setCurrentEntryPassword(cubit, generated);
      return generated;
  }
}

/// Reads [bytes] as a key file, asking for a passphrase while the file needs one. [tryFirst] (for example the entry's
/// Password field) is used silently before the user is asked. Returns the final result, or null when the user cancelled.
Future<SshKeyParseResult?> readKeyFileAskingPassphrase(
  BuildContext context,
  Uint8List bytes, {
  String? tryFirst,
}) async {
  var attempt = tryFirst == null || tryFirst.isEmpty ? null : tryFirst;
  var asked = false;
  while (true) {
    final result = await parseSshKeyFileAsync(bytes, passphrase: attempt);
    if (result is! SshKeyNeedsPassphrase && result is! SshKeyWrongPassphrase) return result;
    if (!context.mounted) return null;
    // The wrong-passphrase message is only for a passphrase the user typed, not for the silent attempt
    final entered = await askKeyPassphrase(context, wrong: asked);
    if (entered == null) return null;
    asked = true;
    attempt = entered;
  }
}

/// Asks for the passphrase of a key file. Returns null when cancelled. [wrong] says the last passphrase did not open it.
Future<String?> askKeyPassphrase(BuildContext context, {required bool wrong}) => showDialog<String>(
  context: context,
  builder: (context) => _PassphraseDialog(wrong: wrong),
);

class _PassphraseDialog extends StatefulWidget {
  const _PassphraseDialog({required this.wrong});

  final bool wrong;

  @override
  State<_PassphraseDialog> createState() => _PassphraseDialogState();
}

class _PassphraseDialogState extends State<_PassphraseDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text;
    if (value.isEmpty) return;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(str.sshAgentKeyPassphraseTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(str.sshAgentKeyPassphraseBody),
          if (widget.wrong)
            Padding(
              padding: const EdgeInsets.only(top: 8.0),
              child: Text(str.sshAgentKeyPassphraseWrong, style: TextStyle(color: theme.colorScheme.error)),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: InputDecoration(labelText: str.sshAgentKeyPassphraseLabel),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(str.alertCancel)),
        FilledButton(onPressed: _submit, child: Text(str.alertOk)),
      ],
    );
  }
}
