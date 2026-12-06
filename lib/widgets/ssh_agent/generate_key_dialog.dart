// The "Generate a new SSH key" dialog of the entry editor. It makes a key (in the background where the platform allows),
// stores it as a protected attachment with its .pub, and sets the entry's KeeAgent settings and Kee Vault policy. Nothing
// is saved until the entry itself is saved.
import 'dart:async';

import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/ssh_agent/keeagent/ssh_key_entry_builder.dart';
import 'package:keevault/ssh_agent/keys/key_generator.dart';
import 'package:keevault/ssh_agent/keys/key_generator_background.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';
import 'package:keevault/widgets/ssh_agent/key_passphrase.dart';
import 'package:material_ui/material_ui.dart';

/// Makes a key of [type] with [comment]. The default runs it in the background where the platform allows (see
/// `key_generator_background.dart`). Tests pass their own.
typedef SshKeyGenerator = Future<SshPrivateKey> Function(SshKeyGenerationType type, String comment);

/// Shows the dialog for [cubit]'s entry. Returns true when a key was added to the entry.
Future<bool> showGenerateKeyDialog(BuildContext context, EntryCubit cubit, {SshKeyGenerator? generator}) async {
  final added = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => GenerateKeyDialog(cubit: cubit, generator: generator),
  );
  return added ?? false;
}

class GenerateKeyDialog extends StatefulWidget {
  const GenerateKeyDialog({super.key, required this.cubit, this.generator});

  final EntryCubit cubit;
  final SshKeyGenerator? generator;

  @override
  State<GenerateKeyDialog> createState() => _GenerateKeyDialogState();
}

class _GenerateKeyDialogState extends State<GenerateKeyDialog> {
  SshKeyGenerationType _type = SshKeyGenerationType.ed25519;
  late final TextEditingController _comment = TextEditingController(text: currentEntryTitle(widget.cubit));
  bool _protect = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  static Future<SshPrivateKey> _defaultGenerator(SshKeyGenerationType type, String comment) =>
      generateSshKeyInBackground(type, comment: comment);

  Future<void> _generate() async {
    final str = S.of(context);
    final cubit = widget.cubit;
    final comment = _comment.text.trim();
    // The passphrase is chosen first, so that a generated password is in the field before the key is made
    var passphrase = '';
    if (_protect) {
      final chosen = await chooseKeyPassphrase(context, cubit, profile: defaultGeneratorProfile(context));
      if (chosen == null || !mounted) return;
      passphrase = chosen;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final key = await (widget.generator ?? _defaultGenerator)(_type, comment);
      final NewSshKeyEntry built;
      try {
        built = buildNewSshKeyEntry(
          key,
          passphrase: passphrase,
          existingAttachmentNames: currentAttachmentNames(cubit),
        );
      } finally {
        key.wipe();
      }
      // The names were chosen so that they are free, so the attachments keep them
      cubit.attachFile(fileName: built.privateName, bytes: built.privateBytes, isProtected: true);
      cubit.attachFile(fileName: built.publicName, bytes: built.publicBytes);
      // The entry's own settings (its destination constraints) are kept. The policy is not written: the default policy
      // is stored as nothing, and a policy the entry already has must not be replaced by a key being added.
      cubit.setSshSettings(settingsForNewKey(cubit, built.privateName));
      if (mounted) Navigator.of(context).pop(true);
    } on Exception catch (error) {
      // The message is fixed text; the error itself is not logged because it could carry key details
      l.e('SSH key generation failed (${error.runtimeType})');
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = str.sshAgentKeyGenerateFailed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    final busy = _busy;
    return AlertDialog(
      title: Text(str.sshAgentKeyGenerateTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(str.sshAgentKeyTypeLabel, style: theme.textTheme.labelLarge),
            DropdownButton<SshKeyGenerationType>(
              isExpanded: true,
              value: _type,
              items: [
                for (final type in SshKeyGenerationType.values)
                  DropdownMenuItem(value: type, child: Text(_typeLabel(str, type))),
              ],
              onChanged: busy ? null : (type) => setState(() => _type = type ?? _type),
            ),
            if (_type == SshKeyGenerationType.rsa3072 || _type == SshKeyGenerationType.rsa4096)
              Padding(padding: const EdgeInsets.only(top: 4.0, bottom: 8.0), child: Text(str.sshAgentKeyRsaSlow)),
            const SizedBox(height: 8),
            TextField(
              controller: _comment,
              enabled: !busy,
              decoration: InputDecoration(labelText: str.sshAgentKeyCommentLabel),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(str.sshAgentKeyProtectTitle),
              subtitle: Text(str.sshAgentKeyProtectHint),
              value: _protect,
              onChanged: busy ? null : (value) => setState(() => _protect = value),
            ),
            if (!_protect)
              Padding(
                padding: const EdgeInsets.only(bottom: 8.0),
                child: Text(str.sshAgentKeyUnprotectedWarning, style: TextStyle(color: theme.colorScheme.error)),
              ),
            if (busy)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [Text(str.sshAgentKeyGenerating), const LinearProgressIndicator()],
                ),
              ),
            if (_error != null) Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: busy ? null : () => Navigator.of(context).pop(false), child: Text(str.alertCancel)),
        FilledButton(onPressed: busy ? null : () => unawaited(_generate()), child: Text(str.sshAgentKeyGenerateAction)),
      ],
    );
  }

  static String _typeLabel(S str, SshKeyGenerationType type) => switch (type) {
    SshKeyGenerationType.ed25519 => str.sshAgentKeyTypeEd25519,
    SshKeyGenerationType.rsa3072 => str.sshAgentKeyTypeRsa3072,
    SshKeyGenerationType.rsa4096 => str.sshAgentKeyTypeRsa4096,
    SshKeyGenerationType.ecdsaP256 => str.sshAgentKeyTypeEcdsaP256,
  };
}
