// "Show ~/.ssh/config block": the block for one key, with a copy button. The text is the same as `sshConfigBlockForKey`
// returns, so what is copied is what the unit tests check.
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/kee_clipboard.dart';
import 'package:keevault/ssh_agent/app/config_snippets.dart';
import 'package:material_ui/material_ui.dart';

/// The `~/.ssh/<keyName>.pub` path ssh reads for the key, as the user sees it.
String sshPublicKeyDisplayPath(String keyName) => '~/.ssh/$keyName.pub';

/// Shows the block for [hosts] and the key [keyName]. [agentPath] is the agent's socket (with `~`) when it is listening,
/// otherwise null and the block has no IdentityAgent line.
Future<void> showSshConfigBlockDialog(
  BuildContext context, {
  required List<String> hosts,
  required String keyName,
  required String? agentPath,
}) => showDialog<void>(
  context: context,
  builder: (context) => _SshConfigBlockDialog(hosts: hosts, keyName: keyName, agentPath: agentPath),
);

/// The block text for the dialog (also used by the tests).
String sshConfigBlockText({required List<String> hosts, required String keyName, required String? agentPath}) =>
    sshConfigBlockForKey(hosts: hosts, publicKeyPath: sshPublicKeyDisplayPath(keyName), agentPath: agentPath);

class _SshConfigBlockDialog extends StatelessWidget {
  const _SshConfigBlockDialog({required this.hosts, required this.keyName, required this.agentPath});

  final List<String> hosts;
  final String keyName;
  final String? agentPath;

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    final block = sshConfigBlockText(hosts: hosts, keyName: keyName, agentPath: agentPath);
    final String? note;
    if (agentPath != null) {
      note = null;
    } else if (PlatformCapabilities.current.supportsSshAgent) {
      note = str.sshAgentHelperConfigNoAgent;
    } else {
      note = str.sshAgentHelperConfigWebNote;
    }
    return AlertDialog(
      title: Text(str.sshAgentHelperConfigTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(str.sshAgentHelperConfigIntro),
            const SizedBox(height: 8),
            Container(
              width: double.maxFinite,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                border: Border.all(color: theme.colorScheme.outlineVariant),
                borderRadius: BorderRadius.circular(4),
              ),
              child: SelectableText(
                block,
                key: const ValueKey('ssh-config-block'),
                style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'monospace'),
              ),
            ),
            const SizedBox(height: 8),
            Text(str.sshAgentHelperConfigSaveFirst(sshPublicKeyDisplayPath(keyName))),
            if (note != null) ...[const SizedBox(height: 8), Text(note, key: const ValueKey('ssh-config-block-note'))],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(str.alertClose)),
        OutlinedButton.icon(
          key: const ValueKey('ssh-config-block-copy'),
          icon: const Icon(Icons.copy),
          label: Text(str.sshAgentHelperConfigCopy),
          onPressed: () => _copy(context, block),
        ),
      ],
    );
  }

  /// The block holds no secret (a host list and paths), so the ordinary clipboard is used.
  Future<void> _copy(BuildContext context, String block) async {
    final messenger = ScaffoldMessenger.of(context);
    final str = S.of(context);
    await KeeClipboard.set(block, false);
    messenger.showSnackBar(SnackBar(content: Text(str.sshAgentCopied), duration: const Duration(seconds: 2)));
  }
}
