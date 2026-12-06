import 'dart:async';

import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/kee_clipboard.dart';
import 'package:keevault/ssh_agent/app/ssh_agent_settings.dart';
import 'package:keevault/ssh_agent/policy/approval.dart';
import 'package:keevault/ssh_agent/ssh_agent_controller.dart';
import 'package:keevault/ssh_agent/transport/agent_listener.dart';
import 'package:keevault/widgets/ssh_agent/auth_sock_helpers.dart';
import 'package:keevault/widgets/ssh_agent/snippets.dart';
import 'package:keevault/widgets/ssh_agent/ssh_agent_scope.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// The settings group for the SSH agent (plan "Discovery", "Approvals", D11): the switch, the status, the socket path,
/// the snippets that point ssh at it, and the device settings for locked lists, approval and the window. Shown only
/// where the platform has an agent (see `settings.dart`).
class SshAgentSettingsGroup extends StatelessWidget {
  const SshAgentSettingsGroup({super.key});

  @override
  Widget build(BuildContext context) {
    // The settings screen only adds this group where there is an agent; the check here keeps the group itself honest
    if (!PlatformCapabilities.current.supportsSshAgent) return const SizedBox.shrink();
    final str = S.of(context);
    final controller = SshAgentScope.of(context);
    return SettingsGroup(
      title: str.sshAgentGroup,
      children: [
        SwitchSettingsTile(
          settingKey: sshAgentEnabledSettingKey,
          title: str.sshAgentEnableTitle,
          subtitle: str.sshAgentEnableDescription,
          defaultValue: sshAgentEnabledDefault,
          onChange: (value) async {
            // Read before the first await. Saved before the restart, which reads the setting.
            final agent = SshAgentScope.read(context);
            await Settings.setValue<bool>(sshAgentEnabledSettingKey, value);
            await agent?.restart();
          },
        ),
        if (controller == null)
          Padding(padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 16.0), child: Text(str.sshAgentStatusStarting))
        else
          ValueListenableBuilder<SshAgentStatus>(
            valueListenable: controller.status,
            builder: (context, status, _) => _StatusAndSocket(status: status),
          ),
        TextInputSettingsTile(
          settingKey: sshAgentSocketPathSettingKey,
          title: str.sshAgentSocketPathTitle,
          helperText: str.sshAgentSocketPathHelper,
          initialValue: sshAgentSocketPathDefault,
          validator: (String? value) => isValidSocketPath(value) ? null : str.sshAgentSocketPathInvalid,
          autovalidateMode: AutovalidateMode.always,
          onChange: (value) async {
            if (!isValidSocketPath(value)) return;
            final agent = SshAgentScope.read(context);
            await Settings.setValue<String>(sshAgentSocketPathSettingKey, value.trim());
            await agent?.restart();
          },
        ),
        RadioSettingsTile<String>(
          title: str.sshAgentListWhileLockedTitle,
          settingKey: sshAgentListWhileLockedSettingKey,
          selected: sshAgentListWhileLockedDefault.name,
          values: <String, String>{
            SshAgentListWhileLocked.empty.name: str.sshAgentListEmpty,
            SshAgentListWhileLocked.promptUnlock.name: str.sshAgentListPromptUnlock,
          },
        ),
        const _ApprovalModeTile(),
        if (PlatformCapabilities.current.supportsPageant) ...[
          SwitchSettingsTile(
            settingKey: sshAgentPageantPipeSettingKey,
            title: str.sshAgentPageantPipeTitle,
            subtitle: str.sshAgentPageantPipeDescription,
            defaultValue: sshAgentPageantPipeDefault,
            onChange: (value) async {
              // Read before the first await. Saved before the restart, which reads the setting.
              final agent = SshAgentScope.read(context);
              await Settings.setValue<bool>(sshAgentPageantPipeSettingKey, value);
              await agent?.restart();
            },
          ),
          SwitchSettingsTile(
            settingKey: sshAgentPageantWindowSettingKey,
            title: str.sshAgentPageantWindowTitle,
            subtitle: str.sshAgentPageantWindowDescription,
            defaultValue: sshAgentPageantWindowDefault,
            onChange: (value) async {
              final agent = SshAgentScope.read(context);
              await Settings.setValue<bool>(sshAgentPageantWindowSettingKey, value);
              await agent?.restart();
            },
          ),
        ],
        SwitchSettingsTile(
          settingKey: sshAgentCloseHidesSettingKey,
          title: str.sshAgentCloseHidesTitle,
          subtitle: str.sshAgentCloseHidesDescription,
          defaultValue: sshAgentCloseHidesDefault,
        ),
        SwitchSettingsTile(
          settingKey: sshAgentNotifyUseSettingKey,
          title: str.sshAgentNotifyUseSettingTitle,
          subtitle: str.sshAgentNotifyUseSettingDescription,
          defaultValue: sshAgentNotifyUseDefault,
        ),
        Divider(height: 0.0),
      ],
    );
  }

  /// Empty (the default path) or an absolute path. The agent checks the length and what is at the path when it starts.
  @visibleForTesting
  static bool isValidSocketPath(String? value) {
    final path = value?.trim() ?? '';
    return path.isEmpty || p.isAbsolute(path);
  }
}

/// Where there is no agent (the web), the agent settings group is replaced by this one line.
class SshAgentWebNoteGroup extends StatelessWidget {
  const SshAgentWebNoteGroup({super.key});

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return SettingsGroup(
      title: str.sshAgentGroup,
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 16.0), child: Text(str.sshAgentWebNote)),
        const Divider(height: 0.0),
      ],
    );
  }
}

/// The status line, and the socket path with its copy button and the snippets once the agent is listening.
class _StatusAndSocket extends StatelessWidget {
  const _StatusAndSocket({required this.status});

  final SshAgentStatus status;

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    final current = status;
    final running = current is SshAgentStatusRunning ? current : null;
    final text = switch (current) {
      SshAgentStatusOff() => str.sshAgentStatusOff,
      SshAgentStatusUnsupported() => str.sshAgentStatusUnsupported,
      SshAgentStatusRunning(:final displayPath) => str.sshAgentStatusRunning(displayPath),
      SshAgentStatusConflict(:final path) => str.sshAgentStatusConflict(path),
      SshAgentStatusFailed(:final reason) => _failureText(str, reason),
    };
    final isProblem = current is SshAgentStatusConflict || current is SshAgentStatusFailed;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: isProblem ? TextStyle(color: theme.colorScheme.error) : null),
          if (running != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: SelectableText(
                    running.displayPath,
                    key: const ValueKey('ssh-agent-socket-path'),
                    style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'monospace'),
                  ),
                ),
                IconButton(
                  key: const ValueKey('ssh-agent-copy-path'),
                  tooltip: str.sshAgentCopyPath,
                  icon: const Icon(Icons.copy),
                  onPressed: () => unawaited(_copy(context, running.displayPath)),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _Snippets(running: running),
            const SizedBox(height: 16),
            SshAuthSockHelpers(path: running.path),
          ],
        ],
      ),
    );
  }

  static String _failureText(S str, SshAgentListenerStartStatus reason) => switch (reason) {
    SshAgentListenerStartStatus.pathTooLong => str.sshAgentStatusPathTooLong,
    SshAgentListenerStartStatus.notASocket => str.sshAgentStatusNotASocket,
    SshAgentListenerStartStatus.unsupported => str.sshAgentStatusUnsupported,
    SshAgentListenerStartStatus.started ||
    SshAgentListenerStartStatus.conflict ||
    SshAgentListenerStartStatus.failed => str.sshAgentStatusFailed,
  };
}

/// The three snippets: all hosts, one host, and the shell line for programs that read SSH_AUTH_SOCK.
class _Snippets extends StatelessWidget {
  const _Snippets({required this.running});

  final SshAgentStatusRunning running;

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    final snippets = [
      (
        key: 'all-hosts',
        title: str.sshAgentSnippetAllHostsTitle,
        intro: str.sshAgentSnippetAllHostsIntro,
        text: sshAllHostsSnippet(running.displayPath),
      ),
      (
        key: 'one-host',
        title: str.sshAgentSnippetHostTitle,
        intro: str.sshAgentSnippetHostIntro,
        text: sshHostSnippet(running.displayPath),
      ),
      (
        key: 'shell',
        title: str.sshAgentSnippetShellTitle,
        intro: str.sshAgentSnippetShellIntro,
        // The real path: a shell does not expand ~ inside the quotes
        text: shellExportSnippet(running.path),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(str.sshAgentSnippetsTitle, style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(str.sshAgentSnippetsIntro),
        for (final snippet in snippets) ...[
          const SizedBox(height: 12),
          Text(snippet.title, style: theme.textTheme.titleSmall),
          Text(snippet.intro),
          const SizedBox(height: 4),
          Row(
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
                    snippet.text,
                    key: ValueKey('ssh-agent-snippet-${snippet.key}'),
                    style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'monospace'),
                  ),
                ),
              ),
              IconButton(
                key: ValueKey('ssh-agent-copy-snippet-${snippet.key}'),
                tooltip: str.sshAgentCopySnippet,
                icon: const Icon(Icons.copy),
                onPressed: () => unawaited(_copy(context, snippet.text)),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Copies [text] with the ordinary clipboard. The socket path and the snippets are not secret, so they are neither
/// concealed nor cleared.
Future<void> _copy(BuildContext context, String text) async {
  final messenger = ScaffoldMessenger.of(context);
  final str = S.of(context);
  await KeeClipboard.set(text, false);
  messenger.showSnackBar(SnackBar(content: Text(str.sshAgentCopied), duration: const Duration(seconds: 2)));
}

/// The approval mode on this device, with the warning when it is "never ask". Stateful so the warning follows the
/// choice.
class _ApprovalModeTile extends StatefulWidget {
  const _ApprovalModeTile();

  @override
  State<_ApprovalModeTile> createState() => _ApprovalModeTileState();
}

class _ApprovalModeTileState extends State<_ApprovalModeTile> {
  late SshApprovalDefault _mode = const FlutterSshAgentSettingsSource().approvalMode;

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RadioSettingsTile<String>(
          title: str.sshAgentApprovalTitle,
          settingKey: sshAgentApprovalModeSettingKey,
          selected: sshAgentApprovalModeDefault.storageName,
          values: <String, String>{
            SshApprovalDefault.askEveryTime.storageName: str.sshAgentApprovalAskEveryTime,
            SshApprovalDefault.rememberUntilLock.storageName: str.sshAgentApprovalRemember,
            SshApprovalDefault.neverAsk.storageName: str.sshAgentApprovalNever,
          },
          onChange: (value) {
            final mode = SshApprovalDefault.values.where((v) => v.storageName == value).firstOrNull;
            if (mode != null) setState(() => _mode = mode);
          },
        ),
        if (_mode == SshApprovalDefault.neverAsk)
          Padding(
            padding: const EdgeInsets.fromLTRB(16.0, 0.0, 16.0, 8.0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.warning_amber, color: theme.colorScheme.error),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(str.sshAgentApprovalNeverWarning, style: TextStyle(color: theme.colorScheme.error)),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
