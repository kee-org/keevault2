// The "SSH key" section of the entry editor, beside the integration settings. Edits go to the entry's edit model through
// EntryCubit and are written to the entry only on commit (see EditEntryViewModel.commit).
import 'dart:async';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/kee_clipboard.dart';
import 'package:keevault/model/entry.dart';
import 'package:keevault/ssh_agent/app/config_snippets.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/keeagent/keevault_ssh_policy.dart';
import 'package:keevault/widgets/ssh_agent/entry_ssh_key_info.dart';
import 'package:keevault/widgets/ssh_agent/export_key.dart';
import 'package:keevault/widgets/ssh_agent/generate_key_dialog.dart';
import 'package:keevault/widgets/ssh_agent/git_signing_dialog.dart';
import 'package:keevault/widgets/ssh_agent/helpers.dart';
import 'package:keevault/widgets/ssh_agent/import_key.dart';
import 'package:keevault/widgets/ssh_agent/key_passphrase.dart';
import 'package:keevault/widgets/ssh_agent/ssh_config_block_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// The SSH key section. Key files are imported (with conversion) and keys generated through the dialogs in this library.
class EntrySshSectionWidget extends StatefulWidget {
  const EntrySshSectionWidget({super.key});

  @override
  State<EntrySshSectionWidget> createState() => _EntrySshSectionWidgetState();
}

class _EntrySshSectionWidgetState extends State<EntrySshSectionWidget> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return BlocBuilder<EntryCubit, EntryState>(
      builder: (context, state) {
        final entry = (state as EntryLoaded).entry;
        return Padding(
          padding: const EdgeInsets.all(16.0),
          child: ExpansionPanelList(
            expansionCallback: (int index, bool isExpanded) {
              setState(() {
                _isExpanded = !_isExpanded;
              });
            },
            children: [
              ExpansionPanel(
                canTapOnHeader: true,
                isExpanded: _isExpanded,
                headerBuilder: (context, isExpanded) => ListTile(title: Text(str.sshAgentEntryTitle)),
                // The key is read only while the section is open, so closed entries cost nothing
                body: _isExpanded
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(16.0, 0, 16.0, 16.0),
                        child: _SshSectionBody(entry: entry),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SshSectionBody extends StatefulWidget {
  const _SshSectionBody({required this.entry});

  final EditEntryViewModel entry;

  @override
  State<_SshSectionBody> createState() => _SshSectionBodyState();
}

class _SshSectionBodyState extends State<_SshSectionBody> {
  Future<SshEntryKeyInspection>? _inspection;
  String? _inspectionSignature;

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final entry = widget.entry;
    final settings = entry.ssh.settings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(padding: const EdgeInsets.only(bottom: 16.0), child: Text(str.sshAgentEntryExplainer)),
        if (settings == null) _noKeyBody(context) else _keyBody(context, settings),
      ],
    );
  }

  Widget _noKeyBody(BuildContext context) {
    final str = S.of(context);
    final entry = widget.entry;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(entry.ssh.settingsUnreadable ? str.sshAgentEntryUnreadable : str.sshAgentEntryNoKey),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.vpn_key),
              label: Text(str.sshAgentEntryUseKey),
              onPressed: () => unawaited(_chooseKey(context)),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.add),
              label: Text(str.sshAgentEntryGenerate),
              onPressed: () => unawaited(_generateKey(context)),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.file_open),
              label: Text(str.sshAgentEntryImportKey),
              onPressed: () => unawaited(_importKey(context)),
            ),
          ],
        ),
      ],
    );
  }

  /// The buttons that change the key of an entry that has one.
  Widget _keyActions(BuildContext context) {
    final str = S.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.add),
          label: Text(str.sshAgentEntryGenerate),
          onPressed: () => unawaited(_generateKey(context)),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.file_open),
          label: Text(str.sshAgentEntryImportKey),
          onPressed: () => unawaited(_importKey(context)),
        ),
      ],
    );
  }

  Widget _keyBody(BuildContext context, KeeAgentSettings settings) {
    final str = S.of(context);
    final theme = Theme.of(context);
    final entry = widget.entry;
    final cubit = BlocProvider.of<EntryCubit>(context);
    final location = settings.location;
    final attachmentNames = [
      for (final attachment in entry.binaryMapEntries)
        if (attachment.key.key != keeAgentSettingsAttachmentName) attachment.key.key,
    ];
    final keyName = location.attachmentName;
    final keyBinary = entry.binaryMapEntries.firstWhereOrNull((e) => e.key.key == keyName)?.value;
    final publicKeyBinary =
        entry.binaryMapEntries.firstWhereOrNull((e) => e.key.key == '$keyName-cert.pub')?.value ??
        entry.binaryMapEntries.firstWhereOrNull((e) => e.key.key == '$keyName.pub')?.value;
    final supportsAgent = PlatformCapabilities.current.supportsSshAgent;
    final policy = entry.ssh.policy;

    void changeSettings(KeeAgentSettings value) => cubit.setSshSettings(value);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Padding(padding: const EdgeInsets.only(right: 16.0), child: Text(str.sshAgentEntryKeyAttachment)),
            Expanded(
              child: DropdownButton<String>(
                isExpanded: true,
                value: attachmentNames.contains(keyName) ? keyName : null,
                hint: Text(str.sshAgentEntryKeyMissing),
                items: [for (final name in attachmentNames) DropdownMenuItem(value: name, child: Text(name))],
                onChanged: (name) {
                  if (name == null) return;
                  changeSettings(
                    keeAgentSettingsWith(
                      settings,
                      location: KeeAgentLocation(
                        selectedType: KeeAgentLocationType.attachment,
                        attachmentName: name,
                        saveAttachmentToTempFile: location.saveAttachmentToTempFile,
                        fileName: location.fileName,
                        unknownElements: location.unknownElements,
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
        if (keyBinary != null) _inspectionBody(context, keyName, keyBinary, publicKeyBinary),
        Padding(padding: const EdgeInsets.symmetric(vertical: 8.0), child: _keyActions(context)),
        _hostsBody(
          context,
          keyName,
          policy,
          changeHosts: (hosts) => cubit.setSshPolicy(keeVaultPolicyWith(policy, hosts: hosts)),
        ),
        const Divider(),
        if (supportsAgent) ...[
          SwitchListTile(
            title: Text(str.sshAgentEntryAllowUse),
            value: settings.allowUseOfSshKey,
            onChanged: (value) => changeSettings(keeAgentSettingsWith(settings, allowUseOfSshKey: value)),
          ),
          SwitchListTile(
            title: Text(str.sshAgentEntryOfferAutomatically),
            subtitle: Text(str.sshAgentEntryOfferAutomaticallyHint),
            value: settings.addAtDatabaseOpen,
            onChanged: (value) => changeSettings(keeAgentSettingsWith(settings, addAtDatabaseOpen: value)),
          ),
          SwitchListTile(
            title: Text(str.sshAgentEntryAlwaysAsk),
            value: settings.useConfirmConstraintWhenAdding,
            onChanged: (value) => changeSettings(keeAgentSettingsWith(settings, useConfirmConstraintWhenAdding: value)),
          ),
          Row(
            children: [
              Padding(padding: const EdgeInsets.only(right: 16.0), child: Text(str.sshAgentEntryUseFor)),
              Expanded(
                child: DropdownButton<SshKeyUse>(
                  isExpanded: true,
                  value: policy.use,
                  items: [
                    for (final use in SshKeyUse.values) DropdownMenuItem(value: use, child: Text(_useLabel(str, use))),
                  ],
                  onChanged: (use) {
                    if (use == null) return;
                    cubit.setSshPolicy(keeVaultPolicyWith(policy, use: use));
                  },
                ),
              ),
            ],
          ),
          SwitchListTile(
            title: Text(str.sshAgentEntryAllowForwarded),
            subtitle: Text(str.sshAgentEntryAllowForwardedHint),
            value: policy.allowForwarded,
            onChanged: (value) => cubit.setSshPolicy(keeVaultPolicyWith(policy, allowForwarded: value)),
          ),
          ExpansionTile(
            title: Text(str.sshAgentEntryAdvanced),
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            shape: const Border(),
            collapsedShape: const Border(),
            children: [
              SwitchListTile(
                title: Text(str.sshAgentEntryAllowOther),
                subtitle: Text(str.sshAgentEntryAllowOtherWarning, style: TextStyle(color: theme.colorScheme.error)),
                value: policy.allowOther,
                onChanged: (value) => cubit.setSshPolicy(keeVaultPolicyWith(policy, allowOther: value)),
              ),
            ],
          ),
        ],
        if (settings.destinationConstraints.isNotEmpty) _constraintsBody(context, settings.destinationConstraints),
        if (settings.allowUseOfSshKey)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              icon: const Icon(Icons.block),
              label: Text(str.sshAgentEntryStopUsing),
              onPressed: () => changeSettings(keeAgentSettingsWith(settings, allowUseOfSshKey: false)),
            ),
          ),
      ],
    );
  }

  /// The inspection for the current key. It is read again only when the key, its public key file or the Password field
  /// changes.
  Future<SshEntryKeyInspection> _inspectionFor(
    String keyName,
    KdbxBinary keyBinary,
    KdbxBinary? publicKeyBinary,
    String? password,
  ) {
    final signature =
        '$keyName|${keyBinary.valueHashCode}|${publicKeyBinary?.valueHashCode}|${publicKeyBinary?.value.length}|$password';
    if (_inspection == null || _inspectionSignature != signature) {
      _inspectionSignature = signature;
      _inspection = inspectSshEntryKey(
        keyBytes: keyBinary.value,
        publicKeyBytes: publicKeyBinary?.value,
        password: password,
      );
    }
    return _inspection!;
  }

  Widget _inspectionBody(BuildContext context, String keyName, KdbxBinary keyBinary, KdbxBinary? publicKeyBinary) {
    final str = S.of(context);
    final password = widget.entry.fields.firstWhereOrNull((f) => f.key == KdbxKeyCommon.PASSWORD)?.value.getText();
    return FutureBuilder<SshEntryKeyInspection>(
      future: _inspectionFor(keyName, keyBinary, publicKeyBinary, password),
      builder: (context, snapshot) {
        final inspection = snapshot.data;
        if (inspection == null) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(str.sshAgentEntryReading), const LinearProgressIndicator()],
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _inspectionDetails(str, inspection),
              if (inspection.problem == SshEntryKeyProblem.none && inspection.authorizedKeysLine != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8.0),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        icon: const Icon(Icons.copy),
                        label: Text(str.sshAgentEntryCopyPublicKey),
                        onPressed: () => unawaited(_copyPublicKey(context, inspection.authorizedKeysLine!)),
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.save_alt),
                        label: Text(str.sshAgentEntrySavePublicKey),
                        onPressed: () => unawaited(
                          savePublicKeyFile(
                            context,
                            keyName: keyName,
                            authorizedKeysLine: inspection.authorizedKeysLine!,
                          ),
                        ),
                      ),
                      if (PlatformCapabilities.current.supportsSshAgent)
                        OutlinedButton.icon(
                          icon: const Icon(Icons.commit),
                          label: Text(str.sshAgentGitButton),
                          onPressed: () => unawaited(
                            showGitSigningDialog(
                              context,
                              keyName: keyName,
                              authorizedKeysLine: inspection.authorizedKeysLine!,
                              defaultEmail: _emailFromUsername(),
                            ),
                          ),
                        ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.download),
                        label: Text(str.sshAgentEntryExportPrivateKey),
                        onPressed: () => unawaited(_exportPrivateKey(context, keyName, keyBinary.value, false)),
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.warning_amber),
                        label: Text(str.sshAgentEntryExportUnencrypted),
                        onPressed: () => unawaited(_exportPrivateKey(context, keyName, keyBinary.value, true)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _inspectionDetails(S str, SshEntryKeyInspection inspection) {
    final problem = switch (inspection.problem) {
      SshEntryKeyProblem.none => null,
      SshEntryKeyProblem.needsPassphrase => str.sshAgentEntryNeedsPassphrase,
      SshEntryKeyProblem.wrongPassphrase => str.sshAgentEntryWrongPassphrase,
      SshEntryKeyProblem.unsupportedType => str.sshAgentEntryUnsupportedType(inspection.unsupportedTypeName ?? ''),
      SshEntryKeyProblem.unsupportedFormat => str.sshAgentEntryUnsupportedFormat,
      SshEntryKeyProblem.invalid => str.sshAgentEntryInvalidKey,
    };
    if (problem != null) {
      return Text(problem, style: TextStyle(color: Theme.of(context).colorScheme.error));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _detailRow(str.sshAgentEntryType, inspection.typeName ?? ''),
        _detailRow(str.sshAgentEntryFingerprint, inspection.fingerprint ?? ''),
        if (inspection.comment.isNotEmpty) _detailRow(str.sshAgentEntryComment, inspection.comment),
        if (inspection.usesEntryPassword) Text(str.sshAgentEntryUsesPassword),
      ],
    );
  }

  /// The destination constraints, read only. KeePassXC drops them when it edits the entry, so the note says where to edit.
  Widget _constraintsBody(BuildContext context, List<KeeAgentDestinationConstraint> constraints) {
    final str = S.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(str.sshAgentEntryConstraintsTitle, style: theme.textTheme.titleSmall),
          for (final constraint in constraints) ...[
            const SizedBox(height: 8),
            if (constraint.toUser?.isNotEmpty ?? false)
              _detailRow(str.sshAgentEntryConstraintToUser, constraint.toUser!),
            if (constraint.toHost?.isNotEmpty ?? false)
              _detailRow(str.sshAgentEntryConstraintToHost, constraint.toHost!),
            for (final hostKey in constraint.toHostKeys)
              _hostKeyRow(str, str.sshAgentEntryConstraintToHostKey, hostKey),
            if (constraint.fromHost?.isNotEmpty ?? false)
              _detailRow(str.sshAgentEntryConstraintFromHost, constraint.fromHost!),
            for (final hostKey in constraint.fromHostKeys)
              _hostKeyRow(str, str.sshAgentEntryConstraintFromHostKey, hostKey),
          ],
          const SizedBox(height: 8),
          Text(str.sshAgentEntryConstraints(constraints.length)),
        ],
      ),
    );
  }

  Widget _hostKeyRow(S str, String label, KeeAgentHostKey hostKey) {
    final fingerprint = hostKeyFingerprintForDisplay(hostKey.hostKey);
    final value = fingerprint == null
        ? str.sshAgentEntryHostKeyUnreadable
        : hostKey.isCA
        ? str.sshAgentEntryHostKeyCa(fingerprint)
        : fingerprint;
    return _detailRow(label, value);
  }

  Widget _detailRow(String label, String value) =>
      Padding(padding: const EdgeInsets.only(bottom: 4.0), child: Text('$label: $value'));

  /// The host names editor and the `~/.ssh/config` block button. Shown on every platform with a key, because the block
  /// is useful wherever the agent is running elsewhere (on web it has no IdentityAgent line).
  Widget _hostsBody(
    BuildContext context,
    String keyName,
    KeeVaultSshPolicy policy, {
    required void Function(List<String> hosts) changeHosts,
  }) {
    final str = S.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _HostNamesEditor(hosts: policy.hosts, onChanged: changeHosts),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.article_outlined),
                label: Text(str.sshAgentHelperConfigButton),
                onPressed: policy.hosts.isEmpty
                    ? null
                    : () => unawaited(
                        showSshConfigBlockDialog(
                          context,
                          hosts: policy.hosts,
                          keyName: keyName,
                          agentPath: runningAgentDisplayPath(context),
                        ),
                      ),
              ),
            ],
          ),
          if (policy.hosts.isEmpty)
            Padding(padding: const EdgeInsets.only(top: 4.0), child: Text(str.sshAgentHelperConfigNoHosts)),
        ],
      ),
    );
  }

  /// The entry's username when it looks like an email address, for the Git signing dialog.
  String _emailFromUsername() {
    final user = widget.entry.fields.firstWhereOrNull((f) => f.key == KdbxKeyCommon.USER_NAME)?.value.getText() ?? '';
    return isValidSigningEmail(user.trim()) ? user.trim() : '';
  }

  String _useLabel(S str, SshKeyUse use) => switch (use) {
    SshKeyUse.auth => str.sshAgentEntryUseForAuth,
    SshKeyUse.sign => str.sshAgentEntryUseForSign,
    SshKeyUse.both => str.sshAgentEntryUseForBoth,
  };

  /// Asks whether to use an attachment that is already in the entry or to import a key file, then sets the settings.
  Future<void> _chooseKey(BuildContext context) async {
    final cubit = BlocProvider.of<EntryCubit>(context);
    final candidates = [for (final key in candidateKeyAttachments(widget.entry.binaryMapEntries)) key.key];
    final choice = await showDialog<_KeyChoice>(
      routeSettings: RouteSettings(),
      context: context,
      builder: (context) => _KeyChoiceDialog(candidates: candidates),
    );
    if (choice == null || !context.mounted) return;
    if (choice.attachNew) {
      // The import sets the entry's key itself
      await importSshKeyFile(context, cubit);
      return;
    }
    final keyName = choice.existing;
    if (keyName == null) return;
    cubit.setSshSettings(keeAgentSettingsForAttachment(keyName));
  }

  Future<void> _generateKey(BuildContext context) async {
    final cubit = BlocProvider.of<EntryCubit>(context);
    await showGenerateKeyDialog(context, cubit);
  }

  Future<void> _importKey(BuildContext context) async {
    final cubit = BlocProvider.of<EntryCubit>(context);
    await importSshKeyFile(context, cubit);
  }

  Future<void> _exportPrivateKey(BuildContext context, String keyName, Uint8List keyBytes, bool unencrypted) =>
      exportPrivateKey(
        context,
        keyName: keyName,
        keyBytes: keyBytes,
        entryPassword: entryPassword(widget.entry),
        unencrypted: unencrypted,
      );

  /// Copies the authorized_keys line. The public key is not secret, so the ordinary clipboard is used.
  Future<void> _copyPublicKey(BuildContext context, String line) async {
    final str = S.of(context);
    final messenger = ScaffoldMessenger.of(context);
    await KeeClipboard.set(line, false);
    messenger.showSnackBar(SnackBar(content: Text(str.sshAgentCopied), duration: const Duration(seconds: 2)));
  }
}

/// What the user chose in the dialog: an attachment that is already in the entry, or a new key file.
class _KeyChoice {
  const _KeyChoice.existing(String name) : existing = name, attachNew = false;
  const _KeyChoice.attachNew() : existing = null, attachNew = true;

  final String? existing;
  final bool attachNew;
}

class _KeyChoiceDialog extends StatefulWidget {
  const _KeyChoiceDialog({required this.candidates});

  final List<String> candidates;

  @override
  State<_KeyChoiceDialog> createState() => _KeyChoiceDialogState();
}

class _KeyChoiceDialogState extends State<_KeyChoiceDialog> {
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return AlertDialog(
      title: Text(str.sshAgentEntryChooseTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.candidates.isEmpty)
            Text(str.sshAgentEntryNoCandidates)
          else ...[
            Text(str.sshAgentEntryChooseExisting),
            DropdownButton<String>(
              isExpanded: true,
              value: _selected ?? widget.candidates.first,
              items: [for (final name in widget.candidates) DropdownMenuItem(value: name, child: Text(name))],
              onChanged: (name) => setState(() => _selected = name),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(str.alertCancel)),
        OutlinedButton.icon(
          icon: const Icon(Icons.attach_file),
          label: Text(str.sshAgentEntryAttachKeyFile),
          onPressed: () => Navigator.of(context).pop(const _KeyChoice.attachNew()),
        ),
        if (widget.candidates.isNotEmpty)
          FilledButton(
            onPressed: () => Navigator.of(context).pop(_KeyChoice.existing(_selected ?? widget.candidates.first)),
            child: Text(str.sshAgentEntryUseAttachment),
          ),
      ],
    );
  }
}

/// The host names for the key, as chips with a remove button, and a field to add one. A name is checked as an
/// `ssh_config` Host pattern before it is added; an invalid one is kept in the field with a message.
class _HostNamesEditor extends StatefulWidget {
  const _HostNamesEditor({required this.hosts, required this.onChanged});

  final List<String> hosts;
  final void Function(List<String> hosts) onChanged;

  @override
  State<_HostNamesEditor> createState() => _HostNamesEditorState();
}

class _HostNamesEditorState extends State<_HostNamesEditor> {
  final TextEditingController _controller = TextEditingController();
  bool _invalid = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _add() {
    final host = _controller.text.trim();
    if (host.isEmpty) return;
    if (!isValidSshHostPattern(host)) {
      setState(() => _invalid = true);
      return;
    }
    setState(() => _invalid = false);
    _controller.clear();
    if (widget.hosts.contains(host)) return;
    widget.onChanged([...widget.hosts, host]);
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(str.sshAgentHostsTitle, style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(str.sshAgentHostsIntro),
        const SizedBox(height: 8),
        if (widget.hosts.isEmpty)
          Text(str.sshAgentHostsEmpty)
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final host in widget.hosts)
                Chip(
                  label: Text(host),
                  deleteButtonTooltipMessage: str.sshAgentHostsRemove,
                  onDeleted: () => widget.onChanged([...widget.hosts]..remove(host)),
                ),
            ],
          ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('ssh-hosts-field'),
                controller: _controller,
                decoration: InputDecoration(
                  hintText: str.sshAgentHostsHint,
                  errorText: _invalid ? str.sshAgentHostsInvalid : null,
                ),
                onSubmitted: (_) => _add(),
                onChanged: (_) {
                  if (_invalid) setState(() => _invalid = false);
                },
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(key: const ValueKey('ssh-hosts-add'), onPressed: _add, child: Text(str.sshAgentHostsAdd)),
          ],
        ),
      ],
    );
  }
}
