// The SSH_AUTH_SOCK helpers in the agent settings group (plan "Discovery"). Each one asks the helper what this device
// has, shows exactly what it will do, and asks first:
//  - Linux with systemd: writes or removes Kee Vault's own environment.d file (nothing else is touched).
//  - macOS: `launchctl setenv` for this login (and `unsetenv` to undo), and optionally a LaunchAgent plist. UNVERIFIED on
//    a real Mac: written on Linux. The sandbox may block the plist folder or launchctl; then the commands are shown.
//  - Windows: only shows the `setx` command to copy.
// Kee Vault never edits dotfiles.
import 'dart:async';

import 'package:keevault/generated/l10n.dart';
import 'package:keevault/kee_clipboard.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/ssh_agent/app/config_snippets.dart';
import 'package:keevault/ssh_agent/app/ssh_helpers.dart';
import 'package:keevault/widgets/dialog_utils.dart';
import 'package:keevault/widgets/ssh_agent/helpers.dart';
import 'package:material_ui/material_ui.dart';

/// The helper rows, for the socket at [path] (absolute). Shown under the snippets while the agent listens.
class SshAuthSockHelpers extends StatefulWidget {
  const SshAuthSockHelpers({super.key, required this.path});

  final String path;

  @override
  State<SshAuthSockHelpers> createState() => _SshAuthSockHelpersState();
}

class _SshAuthSockHelpersState extends State<SshAuthSockHelpers> {
  SshHelperEnvironment? _env;
  OwnedFileState _environmentD = OwnedFileState.absent;
  OwnedFileState _launchAgent = OwnedFileState.absent;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final env = await sshHelpers.environment();
    final home = env.homeDirectory;
    var environmentD = OwnedFileState.absent;
    var launchAgent = OwnedFileState.absent;
    if (home != null) {
      if (env.systemdUserSession) environmentD = await sshHelpers.environmentDState(home);
      if (env.macOS) launchAgent = await sshHelpers.launchAgentState(home);
    }
    if (!mounted) return;
    setState(() {
      _env = env;
      _environmentD = environmentD;
      _launchAgent = launchAgent;
    });
  }

  @override
  Widget build(BuildContext context) {
    final env = _env;
    if (env == null) return const SizedBox.shrink();
    final str = S.of(context);
    final theme = Theme.of(context);
    final children = <Widget>[];
    if (env.systemdUserSession && env.homeDirectory != null) {
      children.add(_environmentDRow(str, env.homeDirectory!));
    }
    if (env.macOS) {
      children.add(_macRow(str, env.homeDirectory));
    }
    if (env.windows) {
      children.add(_windowsRow(str, theme));
    }
    if (children.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final child in children) ...[child, const SizedBox(height: 16)],
      ],
    );
  }

  Widget _environmentDRow(S str, String home) {
    final path = sshEnvironmentDPath(home);
    final ours = _environmentD == OwnedFileState.ours;
    return _HelperSection(
      title: str.sshAgentHelperSystemdTitle,
      intro: str.sshAgentHelperSystemdIntro,
      children: [
        if (ours) Text(str.sshAgentHelperSystemdActive(path)),
        if (_environmentD == OwnedFileState.notOurs) Text(str.sshAgentHelperNotOurs),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (!ours && _environmentD != OwnedFileState.notOurs)
              OutlinedButton(
                onPressed: () => unawaited(_writeEnvironmentD(str, home)),
                child: Text(str.sshAgentHelperSystemdTitle),
              ),
            if (ours)
              OutlinedButton.icon(
                icon: const Icon(Icons.delete_outline),
                label: Text(str.sshAgentHelperRemove),
                onPressed: () => unawaited(_removeEnvironmentD(str, home)),
              ),
          ],
        ),
      ],
    );
  }

  Widget _macRow(S str, String? home) {
    final theme = Theme.of(context);
    final plistPath = home == null ? null : sshLaunchAgentPath(home);
    final sessionCommand = 'launchctl setenv $sshAuthSockVariable ${shellWord(widget.path)}';
    return _HelperSection(
      title: str.sshAgentHelperMacSessionTitle,
      intro: '${str.sshAgentHelperMacSessionIntro} ${str.sshAgentHelperMacUnverified}',
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton(
              onPressed: () => unawaited(_setLaunchctl(str, sessionCommand)),
              child: Text(str.sshAgentHelperMacSet),
            ),
            OutlinedButton(onPressed: () => unawaited(_unsetLaunchctl(str)), child: Text(str.sshAgentHelperMacUndo)),
          ],
        ),
        if (plistPath != null) ...[
          const SizedBox(height: 12),
          Text(str.sshAgentHelperMacAgentTitle, style: theme.textTheme.titleSmall),
          Text(str.sshAgentHelperMacAgentIntro(plistPath)),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_launchAgent == OwnedFileState.ours) Text(str.sshAgentHelperMacAgentActive(plistPath)),
              if (_launchAgent == OwnedFileState.notOurs) Text(str.sshAgentHelperNotOurs),
              if (_launchAgent != OwnedFileState.ours && _launchAgent != OwnedFileState.notOurs)
                OutlinedButton.icon(
                  icon: const Icon(Icons.save_alt),
                  label: Text(str.sshAgentHelperMacAgentInstall),
                  onPressed: () => unawaited(_writeLaunchAgent(str, home!)),
                ),
              if (_launchAgent == OwnedFileState.ours)
                OutlinedButton.icon(
                  icon: const Icon(Icons.delete_outline),
                  label: Text(str.sshAgentHelperRemove),
                  onPressed: () => unawaited(_removeLaunchAgent(str, home!)),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _windowsRow(S str, ThemeData theme) {
    final command = 'setx $sshAuthSockVariable ${widget.path}';
    return _HelperSection(
      title: str.sshAgentHelperWindowsTitle,
      intro: str.sshAgentHelperWindowsIntro,
      children: [
        Row(
          children: [
            Expanded(
              child: SelectableText(
                command,
                key: const ValueKey('ssh-agent-setx-command'),
                style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'monospace'),
              ),
            ),
            IconButton(
              tooltip: str.sshAgentCopySnippet,
              icon: const Icon(Icons.copy),
              onPressed: () => unawaited(_copy(str, command)),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _writeEnvironmentD(S str, String home) async {
    final path = sshEnvironmentDPath(home);
    final content = environmentDFile(widget.path);
    final confirmed = await DialogUtils.showConfirmDialog(
      context: context,
      params: ConfirmDialogParams(
        title: str.sshAgentHelperWriteTitle,
        content: str.sshAgentHelperWriteBody(path, content),
        positiveButtonText: str.sshAgentHelperWriteAction,
        negativeButtonText: str.alertCancel,
      ),
    );
    if (!confirmed || !mounted) return;
    final outcome = await sshHelpers.writeEnvironmentD(home, widget.path);
    if (!mounted) return;
    switch (outcome) {
      case OwnedFileOutcome.written:
        await _report(str.sshAgentHelperWritten);
      case OwnedFileOutcome.notOurs:
        await _report(str.sshAgentHelperNotOurs);
      case OwnedFileOutcome.failed:
        await _showCommands(str, path, content);
      case OwnedFileOutcome.removed || OwnedFileOutcome.absent:
        break;
    }
    await _load();
  }

  Future<void> _removeEnvironmentD(S str, String home) async {
    final path = sshEnvironmentDPath(home);
    final confirmed = await DialogUtils.showConfirmDialog(
      context: context,
      params: ConfirmDialogParams(
        title: str.sshAgentHelperRemoveTitle,
        content: str.sshAgentHelperRemoveBody(path),
        positiveButtonText: str.sshAgentHelperRemove,
        negativeButtonText: str.alertCancel,
      ),
    );
    if (!confirmed || !mounted) return;
    final outcome = await sshHelpers.removeEnvironmentD(home);
    if (!mounted) return;
    await _report(outcome == OwnedFileOutcome.removed ? str.sshAgentHelperRemoved : str.sshAgentHelperFailed);
    await _load();
  }

  Future<void> _writeLaunchAgent(S str, String home) async {
    final path = sshLaunchAgentPath(home);
    final content = launchAgentPlist(widget.path, sshLaunchAgentLabel);
    final confirmed = await DialogUtils.showConfirmDialog(
      context: context,
      params: ConfirmDialogParams(
        title: str.sshAgentHelperWriteTitle,
        content: str.sshAgentHelperWriteBody(path, content),
        positiveButtonText: str.sshAgentHelperWriteAction,
        negativeButtonText: str.alertCancel,
      ),
    );
    if (!confirmed || !mounted) return;
    final outcome = await sshHelpers.writeLaunchAgent(home, widget.path);
    if (!mounted) return;
    switch (outcome) {
      case OwnedFileOutcome.written:
        await _report(str.sshAgentHelperWritten);
      case OwnedFileOutcome.notOurs:
        await _report(str.sshAgentHelperNotOurs);
      case OwnedFileOutcome.failed:
        await _showCommands(str, path, content);
      case OwnedFileOutcome.removed || OwnedFileOutcome.absent:
        break;
    }
    await _load();
  }

  Future<void> _removeLaunchAgent(S str, String home) async {
    final path = sshLaunchAgentPath(home);
    final confirmed = await DialogUtils.showConfirmDialog(
      context: context,
      params: ConfirmDialogParams(
        title: str.sshAgentHelperRemoveTitle,
        content: str.sshAgentHelperRemoveBody(path),
        positiveButtonText: str.sshAgentHelperRemove,
        negativeButtonText: str.alertCancel,
      ),
    );
    if (!confirmed || !mounted) return;
    final outcome = await sshHelpers.removeLaunchAgent(home);
    if (!mounted) return;
    await _report(outcome == OwnedFileOutcome.removed ? str.sshAgentHelperRemoved : str.sshAgentHelperFailed);
    await _load();
  }

  Future<void> _setLaunchctl(S str, String command) async {
    final confirmed = await DialogUtils.showConfirmDialog(
      context: context,
      params: ConfirmDialogParams(
        title: str.sshAgentHelperMacSessionTitle,
        content: command,
        positiveButtonText: str.sshAgentHelperMacSet,
        negativeButtonText: str.alertCancel,
      ),
    );
    if (!confirmed || !mounted) return;
    final code = await sshHelpers.run('/bin/launchctl', ['setenv', sshAuthSockVariable, widget.path]);
    if (!mounted) return;
    if (code == 0) {
      await _report(str.sshAgentHelperSetDone);
    } else {
      await _showCommands(str, null, command);
    }
  }

  Future<void> _unsetLaunchctl(S str) async {
    final code = await sshHelpers.run('/bin/launchctl', ['unsetenv', sshAuthSockVariable]);
    if (!mounted) return;
    if (code == 0) {
      await _report(str.sshAgentHelperRemoved);
    } else {
      await _showCommands(str, null, 'launchctl unsetenv $sshAuthSockVariable');
    }
  }

  Future<void> _copy(S str, String text) async {
    final messenger = ScaffoldMessenger.of(context);
    await KeeClipboard.set(text, false);
    messenger.showSnackBar(SnackBar(content: Text(str.sshAgentCopied), duration: const Duration(seconds: 2)));
  }

  Future<void> _report(String text) async {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 4)));
  }

  /// The helper could not do it: show the text (a file to create, or a command) to run by hand.
  Future<void> _showCommands(S str, String? path, String text) async {
    l.i('ssh helper: falling back to showing commands');
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(str.sshAgentHelperFailed),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(str.sshAgentHelperRunInstead),
              const SizedBox(height: 8),
              SelectableText(
                path == null ? text : '$path\n\n$text',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontFamily: 'monospace'),
              ),
            ],
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(str.alertClose))],
      ),
    );
  }
}

/// A title, an explanation and the row's controls.
class _HelperSection extends StatelessWidget {
  const _HelperSection({required this.title, required this.intro, required this.children});

  final String title;
  final String intro;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(intro),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }
}
