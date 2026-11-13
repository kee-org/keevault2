import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:material_ui/material_ui.dart';

import '../cubit/account_cubit.dart';
import '../cubit/app_settings_cubit.dart';
import '../cubit/vault_cubit.dart';
import '../files/vault_export.dart';
import '../generated/l10n.dart';

/// Web only (spec 8.4): whether the browser protects this site's storage from automatic deletion and, for a free (no
/// account) vault, when it was last backed up, with a button to export one.
class WebStorageSettingsGroup extends StatelessWidget {
  const WebStorageSettingsGroup({super.key});

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return BlocBuilder<AppSettingsCubit, AppSettingsState>(
      builder: (context, settingsState) {
        final settings = settingsState as AppSettingsBasic;
        final persistent = settings.webStoragePersistent;
        final isFreeUser = BlocProvider.of<AccountCubit>(context).state is AccountLocalOnly;
        final lastExported = settings.freeVaultLastExportedAt;
        return SettingsGroup(
          title: str.webStorageGroup,
          children: [
            SettingsContainer(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 8.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            persistent == true
                                // A free vault has no other copy, so even a granted persistence is only partial protection
                                ? (isFreeUser ? Icons.gpp_maybe_outlined : Icons.shield_outlined)
                                : Icons.warning_amber,
                            color: persistent == false ? Theme.of(context).colorScheme.error : null,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              persistent == null
                                  ? str.webStorageUnknown
                                  : persistent
                                  ? (isFreeUser ? str.webStoragePartlyProtectedFree : str.webStoragePersistent)
                                  : str.webStorageNotPersistent,
                            ),
                          ),
                        ],
                      ),
                      if (isFreeUser) ...[
                        const SizedBox(height: 12),
                        Text(
                          lastExported == null
                              ? str.freeVaultNeverBackedUp
                              : str.freeVaultLastBackup(
                                  MaterialLocalizations.of(context).formatMediumDate(lastExported.toLocal()),
                                ),
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: FilledButton(
                            onPressed: () async {
                              final vaultState = BlocProvider.of<VaultCubit>(context).state;
                              if (vaultState is VaultLoaded) await exportOpenVault(context, vaultState);
                            },
                            child: Text(str.freeVaultExportBackup),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
