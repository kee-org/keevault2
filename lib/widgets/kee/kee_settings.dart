import 'dart:async';

import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/kprpc/app/kprpc_settings.dart';
import 'package:keevault/kprpc/kee_links.dart';
import 'package:keevault/kprpc/kprpc_controller.dart';
import 'package:keevault/kprpc/transport/event_session.dart';
import 'package:keevault/widgets/dialog_utils.dart';
import 'package:keevault/widgets/kee/kee_scope.dart';
import 'package:keevault/web/browser_family.dart';
import 'package:material_ui/material_ui.dart';

/// The settings group for the Kee browser extension on the web (plan K2 step 3): the connection state, where to get Kee
/// when it is missing, and how to keep the connection alive.
class KeeWebSettingsGroup extends StatelessWidget {
  const KeeWebSettingsGroup({super.key});

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final controller = KeeControllerScope.of(context);
    return SettingsGroup(
      title: str.keeBrowserExtensionGroup,
      children: [
        const _PasskeysSwitch(),
        SettingsContainer(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (controller == null)
                    Text(str.keeStatusStarting)
                  else
                    ValueListenableBuilder<KeeConnectionState>(
                      valueListenable: controller.connectionState,
                      builder: (context, state, _) => _WebStatus(state: state),
                    ),
                  const SizedBox(height: 12),
                  Text(str.keeKeepOpenAdvice),
                ],
              ),
            ),
            Divider(height: 0.0),
          ],
        ),
      ],
    );
  }
}

/// The passkey switch (plan P4.4), in both Kee settings groups: the desktop server and the web event session advertise
/// passkeys from the same setting, from the next session on.
class _PasskeysSwitch extends StatelessWidget {
  const _PasskeysSwitch();

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return SwitchSettingsTile(
      settingKey: kprpcPasskeysEnabledSettingKey,
      title: str.keePasskeysTitle,
      subtitle: str.keePasskeysDescription,
      defaultValue: kprpcPasskeysEnabledDefault,
      onChange: (value) async {
        await Settings.setValue<bool>(kprpcPasskeysEnabledSettingKey, value);
      },
    );
  }
}

class _WebStatus extends StatelessWidget {
  const _WebStatus({required this.state});

  final KeeConnectionState state;

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final family = currentBrowserFamily;
    final text = switch (state) {
      KeeConnectionState.inactive => str.keeStatusInactive,
      KeeConnectionState.waiting => str.keeStatusWaiting,
      KeeConnectionState.notDetected => str.keeStatusNotDetected,
      KeeConnectionState.needsUpdate => str.keeStatusNeedsUpdate,
      KeeConnectionState.enabled => str.keeStatusEnabling,
      KeeConnectionState.connected => str.keeStatusConnected,
    };
    final showStores = state == KeeConnectionState.notDetected || state == KeeConnectionState.needsUpdate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            // Only the store for this browser; both when we cannot tell which it is. Also when Kee needs updating: the
            // store is where people get the new version, and an old Kee that cannot connect looks the same as no Kee.
            if (showStores && family != BrowserFamily.firefox)
              OutlinedButton(
                onPressed: () => unawaited(DialogUtils.openUrl(keeChromeWebStoreUrl)),
                child: Text(str.keeInstallChromium),
              ),
            if (showStores && family != BrowserFamily.chromium)
              OutlinedButton(
                onPressed: () => unawaited(DialogUtils.openUrl(keeFirefoxAddonsUrl)),
                child: Text(str.keeInstallFirefox),
              ),
            // Useful whether or not Kee is installed yet, so it stays once connected.
            OutlinedButton(
              onPressed: () => unawaited(DialogUtils.openUrl(keeTutorialUrl)),
              child: Text(str.keeTutorial),
            ),
          ],
        ),
      ],
    );
  }
}

/// The settings group for the desktop WebSocket server (plan K4): the switch, the port, the server status, the paired
/// clients and the storage notice.
class KeeDesktopSettingsGroup extends StatelessWidget {
  const KeeDesktopSettingsGroup({super.key});

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final controller = KeeControllerScope.of(context);
    return SettingsGroup(
      title: str.keeBrowserExtensionGroup,
      children: [
        SwitchSettingsTile(
          settingKey: kprpcServerEnabledSettingKey,
          title: str.keeEnableTitle,
          subtitle: str.keeEnableDescription,
          defaultValue: kprpcServerEnabledDefault,
          onChange: (value) async {
            // Saved before the restart, which reads the setting.
            final keeController = KeeControllerScope.read(context);
            await Settings.setValue<bool>(kprpcServerEnabledSettingKey, value);
            await keeController?.restartServer();
          },
        ),
        TextInputSettingsTile(
          settingKey: kprpcServerPortSettingKey,
          title: str.keePortTitle,
          helperText: str.keePortDescription,
          initialValue: '$kprpcServerPortDefault',
          keyboardType: TextInputType.number,
          validator: (String? value) {
            final port = int.tryParse(value?.trim() ?? '');
            return port != null && port >= 1024 && port <= 65535 ? null : str.keePortInvalid;
          },
          autovalidateMode: AutovalidateMode.always,
          onChange: (value) async {
            final keeController = KeeControllerScope.read(context);
            await Settings.setValue<String>(kprpcServerPortSettingKey, value.trim());
            await keeController?.restartServer();
          },
        ),
        Padding(padding: const EdgeInsets.fromLTRB(16.0, 0.0, 16.0, 8.0), child: Text(str.keePortDescription)),
        const _PasskeysSwitch(),
        if (controller == null)
          Padding(padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 16.0), child: Text(str.keeStatusStarting))
        else ...[
          ValueListenableBuilder<KprpcServerState>(
            valueListenable: controller.serverState,
            builder: (context, state, _) => Padding(
              padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 8.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_serverStatusText(str, state)),
                  // Without a secret store the keys live in memory only. Nothing is kept while the server is off.
                  if (state.status != KprpcServerStatus.stopped &&
                      state.keyStore == KprpcKeyStorePersistence.memoryOnly)
                    Padding(padding: const EdgeInsets.only(top: 8), child: Text(str.keeNoSecureStorage)),
                ],
              ),
            ),
          ),
          _PairedClients(controller: controller),
        ],
        Divider(height: 0.0),
      ],
    );
  }

  static String _serverStatusText(S str, KprpcServerState state) => switch (state.status) {
    KprpcServerStatus.stopped => str.keeServerStatusOff,
    KprpcServerStatus.running => str.keeServerStatusRunning(state.port, state.authorisedSessions),
    KprpcServerStatus.portConflict => str.keeServerStatusPortConflict(state.port),
    KprpcServerStatus.failed => str.keeServerStatusFailed,
  };
}

/// The clients that have paired with this app, each with a Revoke button (plan K4 step 4).
class _PairedClients extends StatefulWidget {
  const _PairedClients({required this.controller});

  final KprpcController controller;

  @override
  State<_PairedClients> createState() => _PairedClientsState();
}

class _PairedClientsState extends State<_PairedClients> {
  late Future<List<KprpcPairedClient>> _clients;

  @override
  void initState() {
    super.initState();
    _clients = widget.controller.pairedClients();
  }

  void _reload() {
    final next = widget.controller.pairedClients();
    setState(() {
      _clients = next;
    });
  }

  Future<void> _revoke(KprpcPairedClient client) async {
    final str = S.of(context);
    final confirmed = await DialogUtils.showConfirmDialog(
      context: context,
      params: ConfirmDialogParams(
        content: str.keeRevokeConfirm(client.clientName.isEmpty ? str.keePairingUnnamedClient : client.clientName),
        negativeButtonText: str.alertCancel,
        positiveButtonText: str.keeRevoke,
      ),
    );
    if (!confirmed || !mounted) return;
    await widget.controller.revokePairedClient(client.username);
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    return FutureBuilder<List<KprpcPairedClient>>(
      future: _clients,
      builder: (context, snapshot) {
        final clients = snapshot.data;
        if (clients == null) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 0.0),
              child: Text(str.keePairedClientsTitle, style: theme.textTheme.titleSmall),
            ),
            if (clients.isEmpty)
              Padding(padding: const EdgeInsets.fromLTRB(16.0, 4.0, 16.0, 8.0), child: Text(str.keePairedClientsNone)),
            for (final client in clients)
              ListTile(
                title: client.clientName.isEmpty
                    ? Text(str.keePairingUnnamedClient, style: TextStyle(color: theme.colorScheme.error))
                    : Text(client.clientName),
                subtitle: Text(
                  [
                    if (client.clientDescription.isNotEmpty) client.clientDescription,
                    str.keePairedClientExpiry(
                      MaterialLocalizations.of(context).formatMediumDate(client.expiry.toLocal()),
                    ),
                  ].join('\n'),
                ),
                isThreeLine: client.clientDescription.isNotEmpty,
                trailing: TextButton(onPressed: () => unawaited(_revoke(client)), child: Text(str.keeRevoke)),
              ),
          ],
        );
      },
    );
  }
}
