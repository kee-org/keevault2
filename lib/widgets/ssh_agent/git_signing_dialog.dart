// "Configure Git signing" (plan "The six-key problem"). Shows the allowed signers line and the `git config --global`
// commands with copy buttons. Desktop only: "Run these commands" runs exactly the commands shown (after a confirmation
// that lists them), and "Undo" unsets the keys that run set. Files are written only through the file saver the user
// picks from, never by this dialog.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/files/file_exporter.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/kee_clipboard.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/ssh_agent/app/config_snippets.dart';
import 'package:keevault/widgets/dialog_utils.dart';
import 'package:keevault/widgets/ssh_agent/helpers.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the dialog for the key [keyName] whose authorized_keys line is [authorizedKeysLine]. [defaultEmail] fills the
/// email field (the entry's username, when it looks like an email address).
Future<void> showGitSigningDialog(
  BuildContext context, {
  required String keyName,
  required String authorizedKeysLine,
  required String defaultEmail,
}) => showDialog<void>(
  context: context,
  builder: (context) =>
      _GitSigningDialog(keyName: keyName, authorizedKeysLine: authorizedKeysLine, defaultEmail: defaultEmail),
);

/// One command that ran and its exit code (null when it could not start).
typedef _GitRun = ({String display, int? exitCode});

class _GitSigningDialog extends StatefulWidget {
  const _GitSigningDialog({required this.keyName, required this.authorizedKeysLine, required this.defaultEmail});

  final String keyName;
  final String authorizedKeysLine;
  final String defaultEmail;

  @override
  State<_GitSigningDialog> createState() => _GitSigningDialogState();
}

class _GitSigningDialogState extends State<_GitSigningDialog> {
  late final TextEditingController _email = TextEditingController(text: widget.defaultEmail);

  /// From the environment: the home directory, once it is known.
  String? _home;

  /// The allowed signers file: the default under `~/.ssh`, or the path the user saved it to.
  String? _signersPath;
  bool _alsoSignCommits = false;

  /// The commands the last run set, which Undo unsets.
  List<GitConfigCommand> _setByRun = const [];
  List<_GitRun> _results = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadHome());
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _loadHome() async {
    final env = await sshHelpers.environment();
    final home = env.homeDirectory;
    if (!mounted || home == null) return;
    final base = forwardSlashes(home);
    setState(() {
      _home = base;
      _signersPath = '$base/.ssh/allowed_signers';
    });
  }

  String get _publicKeyPath => '$_home/.ssh/${widget.keyName}.pub';

  List<GitConfigCommand> _commands() => [
    ...gitSigningCommands(
      publicKeyPath: _publicKeyPath,
      allowedSignersPath: _signersPath!,
      windowsSystemOpenSsh: PlatformCapabilities.current.usesWindowsSystemOpenSsh,
    ),
    if (_alsoSignCommits) gitCommitSignCommand(),
  ];

  bool get _emailValid => isValidSigningEmail(_email.text.trim());

  String get _signersLine => allowedSignersLine(email: _email.text.trim(), publicKeyLine: widget.authorizedKeysLine);

  Future<void> _saveSigners() async {
    final str = S.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final data = Uint8List.fromList(utf8.encode('$_signersLine\n'));
    try {
      final saved = await FileExporter.instance.saveFile(
        fileName: 'allowed_signers',
        data: data,
        mimeType: 'text/plain',
      );
      if (saved == null || !mounted) return;
      // Only a real file has a path the commands can use. A download keeps the default path.
      if (!FileExporter.instance.isDownload) {
        setState(() => _signersPath = forwardSlashes(saved));
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(FileExporter.instance.isDownload ? str.downloadStarted : str.exported),
          duration: const Duration(seconds: 3),
        ),
      );
    } on Exception catch (error) {
      l.e('Saving the allowed signers file failed (${error.runtimeType})');
      if (mounted) await DialogUtils.showErrorDialog(context, str.vaultStatusError, str.sshAgentExportFailed);
    }
  }

  Future<void> _run() async {
    final str = S.of(context);
    // The commands shown, and the commands run, are this one list
    final shown = _commands();
    final confirmed = await DialogUtils.showConfirmDialog(
      context: context,
      params: ConfirmDialogParams(
        title: str.sshAgentGitRunConfirmTitle,
        content: '${str.sshAgentGitRunConfirmBody}\n\n${shown.map((c) => c.display).join('\n')}',
        positiveButtonText: str.sshAgentGitRunAction,
        negativeButtonText: str.alertCancel,
      ),
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    final results = <_GitRun>[];
    final set = <GitConfigCommand>[];
    for (final command in shown) {
      final code = await sshHelpers.run('git', command.arguments);
      results.add((display: command.display, exitCode: code));
      if (code == 0) set.add(command);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _results = results;
      _setByRun = set;
    });
  }

  Future<void> _undo() async {
    final undo = _setByRun;
    if (undo.isEmpty) return;
    setState(() => _busy = true);
    final results = <_GitRun>[];
    for (final command in undo) {
      final code = await sshHelpers.run('git', command.unsetArguments);
      results.add((display: command.unsetDisplay, exitCode: code));
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _results = results;
      _setByRun = const [];
    });
  }

  Future<void> _copy(String text) async {
    final messenger = ScaffoldMessenger.of(context);
    final str = S.of(context);
    await KeeClipboard.set(text, false);
    messenger.showSnackBar(SnackBar(content: Text(str.sshAgentCopied), duration: const Duration(seconds: 2)));
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    final capabilities = PlatformCapabilities.current;
    final home = _home;
    return AlertDialog(
      title: Text(str.sshAgentGitTitle),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: home == null
              ? const LinearProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(str.sshAgentGitIntro),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      decoration: InputDecoration(
                        labelText: str.sshAgentGitEmail,
                        errorText: _email.text.trim().isEmpty || _emailValid ? null : str.sshAgentGitEmailInvalid,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 8),
                    Text(str.sshAgentGitKeyFile(_publicKeyPath)),
                    if (capabilities.usesWindowsSystemOpenSsh) Text(str.sshAgentGitWindowsNote),
                    const SizedBox(height: 16),
                    Text(str.sshAgentGitAllowedSignersTitle, style: theme.textTheme.titleSmall),
                    const SizedBox(height: 4),
                    _CodeBox(
                      text: _emailValid ? _signersLine : '',
                      copyKey: const ValueKey('git-signers-copy'),
                      onCopy: _emailValid ? () => _copy(_signersLine) : null,
                    ),
                    const SizedBox(height: 4),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.save_alt),
                        label: Text(str.sshAgentGitSaveSigners),
                        onPressed: _emailValid ? () => unawaited(_saveSigners()) : null,
                      ),
                    ),
                    Text(str.sshAgentGitSignersPath(_signersPath ?? '')),
                    const SizedBox(height: 16),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(str.sshAgentGitAlsoSign),
                      subtitle: Text(str.sshAgentGitAlsoSignHint),
                      value: _alsoSignCommits,
                      onChanged: (value) => setState(() => _alsoSignCommits = value ?? false),
                    ),
                    const SizedBox(height: 8),
                    Text(str.sshAgentGitCommandsTitle, style: theme.textTheme.titleSmall),
                    const SizedBox(height: 4),
                    for (final command in _commands())
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: SelectableText(
                                command.display,
                                style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'monospace'),
                              ),
                            ),
                            IconButton(
                              tooltip: str.sshAgentGitCopy,
                              icon: const Icon(Icons.copy),
                              onPressed: () => unawaited(_copy(command.display)),
                            ),
                          ],
                        ),
                      ),
                    if (_results.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      for (final result in _results)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SelectableText(
                                result.display,
                                style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
                              ),
                              Text(
                                result.exitCode == null
                                    ? str.sshAgentGitNotStarted
                                    : str.sshAgentGitResultCode(result.exitCode!),
                                style: result.exitCode == 0 ? null : TextStyle(color: theme.colorScheme.error),
                              ),
                            ],
                          ),
                        ),
                    ],
                    if (_busy) const LinearProgressIndicator(),
                  ],
                ),
        ),
      ),
      actions: [
        OutlinedButton.icon(
          icon: const Icon(Icons.copy_all),
          label: Text(str.sshAgentGitCopyAll),
          onPressed: home == null ? null : () => unawaited(_copy(_commands().map((c) => c.display).join('\n'))),
        ),
        if (capabilities.supportsSshAgent) ...[
          if (_setByRun.isNotEmpty)
            OutlinedButton(onPressed: _busy ? null : () => unawaited(_undo()), child: Text(str.sshAgentGitUndo)),
          FilledButton(
            onPressed: home == null || _busy ? null : () => unawaited(_run()),
            child: Text(str.sshAgentGitRun),
          ),
        ],
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(str.alertClose)),
      ],
    );
  }
}

/// A monospace box with one copy button, for the allowed signers line.
class _CodeBox extends StatelessWidget {
  const _CodeBox({required this.text, required this.copyKey, required this.onCopy});

  final String text;
  final Key copyKey;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final str = S.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              border: Border.all(color: theme.colorScheme.outlineVariant),
              borderRadius: BorderRadius.circular(4),
            ),
            child: SelectableText(
              text,
              key: const ValueKey('git-signers-line'),
              style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'monospace'),
            ),
          ),
        ),
        IconButton(key: copyKey, tooltip: str.sshAgentGitCopy, icon: const Icon(Icons.copy), onPressed: onCopy),
      ],
    );
  }
}
