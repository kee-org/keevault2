import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../cubit/account_cubit.dart';
import '../cubit/app_settings_cubit.dart';
import '../cubit/vault_cubit.dart';
import '../files/vault_export.dart';
import '../generated/l10n.dart';
import '../web/free_vault_backup.dart';

/// Web only (spec 8.4): reminds a free (no account) user, whose vault exists only in this browser's storage, to export a
/// backup. Shown above the vault when [FreeVaultBackupPolicy] says it is due. The copy also points at creating an account.
///
/// It is an inline banner rather than a `ScaffoldMessenger` banner because the messenger shows one banner at a time and
/// the in-app messages (sign-up prompt etc.) replace each other there.
class FreeVaultBackupReminder extends StatefulWidget {
  const FreeVaultBackupReminder({super.key, this.clock = DateTime.now});

  final DateTime Function() clock;

  @override
  State<FreeVaultBackupReminder> createState() => _FreeVaultBackupReminderState();
}

class _FreeVaultBackupReminderState extends State<FreeVaultBackupReminder> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // The state only changes when the vault is saved or exported, but time passes as well
    _timer = Timer.periodic(const Duration(hours: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  static bool isDueFor(AppSettingsBasic settings, DateTime now) => FreeVaultBackupPolicy.isDue(
    now: now.toUtc(),
    modifiedSinceExport: settings.freeVaultModifiedSinceExport,
    persistenceDenied: settings.webStoragePersistent == false,
    lastExportedAt: settings.freeVaultLastExportedAt,
    firstUnexportedChangeAt: settings.freeVaultFirstUnexportedChangeAt,
    remindAfter: settings.freeVaultRemindAfter,
  );

  Future<void> _exportNow() async {
    final vaultState = BlocProvider.of<VaultCubit>(context).state;
    if (vaultState is VaultLoaded) await exportOpenVault(context, vaultState);
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AccountCubit, AccountState>(
      builder: (context, accountState) {
        if (accountState is! AccountLocalOnly) return const SizedBox.shrink();
        return BlocBuilder<AppSettingsCubit, AppSettingsState>(
          builder: (context, settingsState) {
            final settings = settingsState as AppSettingsBasic;
            if (!isDueFor(settings, widget.clock())) return const SizedBox.shrink();
            final str = S.of(context);
            return MaterialBanner(
              leading: const Icon(Icons.save_alt),
              content: Text(
                settings.webStoragePersistent == false
                    ? str.freeVaultBackupReminderUnprotected
                    : str.freeVaultBackupReminder,
              ),
              actions: [
                TextButton(onPressed: _exportNow, child: Text(str.freeVaultBackupNow)),
                TextButton(
                  onPressed: () => unawaited(BlocProvider.of<AppSettingsCubit>(context).freeVaultRemindTomorrow()),
                  child: Text(str.freeVaultRemindTomorrow),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
