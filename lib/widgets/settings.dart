import 'dart:async';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:fluro/fluro.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:keevault/app_package_info.dart';
import 'package:keevault/config/app.dart';
import 'package:keevault/config/routes.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/app_settings_cubit.dart';
import 'package:keevault/cubit/autofill_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/extension_methods.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:matomo_tracker/matomo_tracker.dart';

import '../account/account_management_launcher.dart';
import '../config/platform.dart';
import '../kee_clipboard.dart';
import '../lock/idle_lock_controller.dart';
import 'account_management_ui.dart';
import '../config/platform_capabilities.dart';
import '../cubit/app_rating_cubit.dart';
import '../cubit/filter_cubit.dart';
import '../generated/l10n.dart';

import 'package:package_info_plus/package_info_plus.dart';

import '../logging/logger.dart';
import 'coloured_safe_area_widget.dart';
import 'kee/kee_settings.dart';
import 'device_approval/device_approval_settings_tile.dart';
import 'quick_unlock_settings.dart';
import 'ssh_agent/ssh_agent_settings.dart';
import 'web_storage_settings.dart';
import 'dialog_utils.dart';
import 'centered_max_width.dart';

class SettingsWidget extends StatefulWidget {
  const SettingsWidget({super.key});

  @override
  State<SettingsWidget> createState() => _SettingsWidgetState();
}

class _SettingsWidgetState extends State<SettingsWidget> with TraceableClientMixin {
  @override
  String get actionName => widget.toStringShort();
  final registrationEnabled = PlatformCapabilities.current.registrationEnabled;

  bool _isDeviceQuickUnlockEnabled = false;
  @override
  void initState() {
    super.initState();
    unawaited(_initBiometricStorageStatus());
  }

  Future<void> _initBiometricStorageStatus() async {
    final enabled = await QuickUnlocker().supportsBiometricKeyStore();
    if (mounted) {
      setState(() {
        _isDeviceQuickUnlockEnabled = enabled;
      });
    }
  }

  void _showBlockedReason(VaultCubit vaultCubit) {
    final reason = vaultCubit.accountChangeBlockedReason();
    if (reason == null) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(reason), duration: const Duration(seconds: 8)));
  }

  void changePassword() async {
    final vaultCubit = BlocProvider.of<VaultCubit>(context);
    if (vaultCubit.beginChangePasswordIfPossible()) {
      await AppConfig.router.navigateTo(context, Routes.changePassword, transition: TransitionType.inFromRight);
    } else {
      _showBlockedReason(vaultCubit);
    }
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);

    return BlocBuilder<AccountCubit, AccountState>(
      builder: (context, accountState) {
        final accessChildren = [];
        final accountChildren = [];
        if (accountState is AccountChosen) {
          final userEmail = accountState.user.email;

          accountChildren.add(
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Text('Your account status is ${accountState.user.subscriptionStatus.displayName()}'),
            ),
          );

          if (userEmail != null) {
            if (managesSubscriptionInPortal(accountState.user)) {
              accountChildren.add(
                SettingsContainer(
                  children: [
                    Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 8.0),
                          child: Column(
                            children: [
                              Text(str.manageAccountSettingsDetail),
                              TextButton.icon(
                                icon: Text(str.manageAccount),
                                label: Icon(Icons.open_in_new),
                                onPressed: () async => await AccountManagementUi.open(
                                  context,
                                  accountState.user,
                                  AccountManagementDestination.manageAccount,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Divider(height: 0.0),
                      ],
                    ),
                  ],
                ),
              );
            }

            accessChildren.add(
              SimpleSettingsTile(title: str.changePassword, subtitle: str.changePasswordDetail, onTap: changePassword),
            );
            accountChildren.add(
              SimpleSettingsTile(
                title: str.changeEmailPrefs,
                onTap: () async => await AppConfig.router.navigateTo(
                  context,
                  Routes.changeEmailPrefs,
                  transition: TransitionType.inFromRight,
                ),
              ),
            );

            accountChildren.add(
              SimpleSettingsTile(
                title: str.changeEmail,
                onTap: () {
                  final vaultCubit = BlocProvider.of<VaultCubit>(context);
                  if (!vaultCubit.startEmailChange()) _showBlockedReason(vaultCubit);
                },
              ),
            );
            accountChildren.add(
              SimpleSettingsTile(
                title: str.changeCancelSubscription,
                onTap: () async => await AppConfig.router.navigateTo(
                  context,
                  Routes.changeSubscription,
                  transition: TransitionType.inFromRight,
                ),
              ),
            );
          }
        } else if (accountState is AccountLocalOnly) {
          final subscribeItems = Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 8.0),
                child: Column(
                  children: [
                    Text(
                      'You are using the free version of Kee Vault so automatic backups and access from other devices are not available.',
                    ),
                    TextButton.icon(
                      icon: Text('Sign in ${registrationEnabled ? 'or Subscribe to a' : 'to your'} Kee Vault Account'),
                      label: Icon(Icons.favorite),
                      onPressed: () async {
                        // sign out so user can see initial signin/register page again.
                        final vc = BlocProvider.of<VaultCubit>(context);
                        await BlocProvider.of<AccountCubit>(context).forgetUser(vc.signout);
                      },
                    ),
                  ],
                ),
              ),
              Divider(height: 0.0),
            ],
          );
          accessChildren.add(subscribeItems);
          accountChildren.add(subscribeItems);
          accessChildren.add(
            SimpleSettingsTile(title: str.changePassword, subtitle: str.changePasswordDetail, onTap: changePassword),
          );
        }

        accessChildren.add(
          SettingsContainer(
            children: [
              Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 8.0),
                    child: Column(
                      children: [
                        TextButton.icon(
                          icon: Icon(Icons.history),
                          label: Text(
                            'Need to recover from a mistake in just one entry? You can use the History feature when viewing that entry in order to revert your recent changes.',
                            style: theme.textTheme.bodyMedium,
                          ),
                          onPressed: null,
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 0.0),
                ],
              ),
            ],
          ),
        );

        return BlocBuilder<AutofillCubit, AutofillState>(
          builder: (context, autofillState) {
            return ColouredSafeArea(
              child: _SettingsScreen(
                title: str.settings,
                children: [
                  // Not an app setting: these are stored inside the vault itself, so only offered while one is open
                  BlocBuilder<VaultCubit, VaultState>(
                    builder: (context, vaultState) {
                      if (vaultState is! VaultLoaded) return const SizedBox.shrink();
                      return SettingsGroup(
                        title: str.vaultSettingsSectionVault,
                        children: [
                          SimpleSettingsTile(
                            title: str.vaultSettingsTitle(vaultState.vault.files.current.displayName),
                            subtitle: str.vaultSettingsSubtitle,
                            onTap: () async => await AppConfig.router.navigateTo(
                              context,
                              Routes.vaultSettings,
                              transition: TransitionType.inFromRight,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  SettingsGroup(
                    title: str.setGenTheme,
                    children: [
                      RadioSettingsTile<String>(
                        title: str.setGenTheme,
                        showTitles: false,
                        settingKey: 'theme',
                        values: <String, String>{
                          'sys': str.setGenTitlebarStyleDefault,
                          'lt': str.setGenThemeLt,
                          'dk': str.setGenThemeDk,
                        },
                        selected: 'sys',
                        onChange: (String value) {
                          BlocProvider.of<AppSettingsCubit>(context).changeTheme(value);
                        },
                      ),
                    ],
                  ),
                  if (KeeVaultPlatform.isWeb) const WebStorageSettingsGroup(),
                  if (PlatformCapabilities.current.supportsKeeEventBridge) const KeeWebSettingsGroup(),
                  if (PlatformCapabilities.current.supportsKeeWebSocketServer) const KeeDesktopSettingsGroup(),
                  if (PlatformCapabilities.current.supportsSshAgent) const SshAgentSettingsGroup(),
                  // The web has no agent (plan D12): one line says where to get one. Shown where the Kee web settings are.
                  if (PlatformCapabilities.current.supportsKeeEventBridge) const SshAgentWebNoteGroup(),
                  if (PlatformCapabilities.current.supportsOsAutofill)
                    SettingsGroup(
                      title: str.deviceAutoFill,
                      children: [
                        Visibility(
                          visible: autofillState is AutofillAvailable,
                          child: autofillState is AutofillAvailable
                              ? SettingsContainer(
                                  children: [
                                    AutofillStatusWidget(
                                      isEnabled: autofillState.enabled,
                                      isDeviceQuickUnlockEnabled: _isDeviceQuickUnlockEnabled,
                                    ),
                                  ],
                                )
                              : Container(),
                        ),
                      ],
                    ),
                  if (PlatformCapabilities.current.usesIdleAutoLock)
                    SettingsGroup(
                      title: str.autoLockSettingsGroup,
                      children: [
                        _DropdownSettingTile<int>(
                          title: str.autoLockIdle,
                          settingKey: 'autoLockIdleMinutes',
                          selected: 15,
                          values: <int, String>{
                            for (final minutes in autoLockIdleMinuteOptions)
                              minutes: minutes == 0
                                  ? str.autoLockNever
                                  : minutes % 60 == 0
                                  ? str.autoLockHours(minutes ~/ 60)
                                  : str.autoLockMinutes(minutes),
                          },
                        ),
                        if (PlatformCapabilities.current.supportsOsLockSignal)
                          SwitchSettingsTile(
                            settingKey: 'autoLockOnOsLock',
                            title: str.autoLockOnOsLock,
                            defaultValue: true,
                          ),
                        if (PlatformCapabilities.current.supportsLockOnHide)
                          SwitchSettingsTile(
                            settingKey: 'autoLockOnHide',
                            title: str.autoLockOnHide,
                            defaultValue: false,
                          ),
                      ],
                    ),
                  if (PlatformCapabilities.current.supportsClipboardAutoClear)
                    SettingsGroup(
                      title: str.clipboardSettingsGroup,
                      children: [
                        _DropdownSettingTile<int>(
                          title: str.clipboardClearAfter,
                          subtitle: str.clipboardClearDescription,
                          settingKey: clipboardClearSecondsSettingKey,
                          selected: defaultClipboardClearSeconds,
                          values: <int, String>{
                            for (final seconds in clipboardClearSecondsOptions)
                              seconds: seconds == 0
                                  ? str.clipboardClearNever
                                  : seconds % 60 == 0
                                  ? str.clipboardClearMinutes(seconds ~/ 60)
                                  : str.clipboardClearSeconds(seconds),
                          },
                        ),
                      ],
                    ),
                  if (PlatformCapabilities.current.supportsQuickUnlock)
                    SettingsGroup(
                      title: str.quickSignIn,
                      children: [
                        if (QuickUnlocker().needsEnrolment)
                          const DeviceQuickUnlockSettings()
                        else
                          BiometricSettingWidget(isEnabledOnDevice: _isDeviceQuickUnlockEnabled),
                      ],
                    ),
                  SettingsGroup(
                    title: str.menuSetGeneral,
                    children: [
                      const DeviceApprovalSettingsTile(),
                      SimpleSettingsTile(
                        title: str.genPsTitle,
                        subtitle: str.managePasswordPresets,
                        onTap: () async => await AppConfig.router.navigateTo(
                          context,
                          Routes.passwordPresetManager,
                          transition: TransitionType.inFromRight,
                        ),
                      ),
                      SwitchSettingsTile(
                        settingKey: 'expandGroups',
                        title: str.setGenShowSubgroups,
                        defaultValue: true,
                        onChange: (showChildren) {
                          BlocProvider.of<FilterCubit>(context).changeChildGroupInclusion(showChildren);
                        },
                      ),
                      //TODO:f: Need to store group in DB so this should really be a DB-specific setting.
                      // SwitchSettingsTile(
                      //   settingKey: 'rememberFilterGroup',
                      //   title: str.rememberFilterGroup,
                      //   defaultValue: false,
                      // ),
                      SimpleSettingsTile(
                        title: 'Access / Recovery',
                        child: CenteredSettingsScreen(
                          title: 'Access / Recovery',
                          children: <Widget>[...accessChildren],
                        ),
                      ),
                      SimpleSettingsTile(
                        title: 'Account / Subscription',
                        child: CenteredSettingsScreen(
                          title: 'Account / Subscription',
                          children: <Widget>[...accountChildren],
                        ),
                      ),

                      if (PlatformCapabilities.current.supportsInAppRating)
                        BlocBuilder<AppRatingCubit, AppRatingState>(
                          builder: (context, appRatingState) {
                            return SimpleSettingsTile(
                              enabled: appRatingState is AppRatingReady,
                              title: 'Provide Feedback',
                              onTap: () async {
                                final arc = BlocProvider.of<AppRatingCubit>(context);
                                await arc.showRatingDialog(context);
                              },
                            );
                          },
                        ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class BiometricSettingWidget extends StatefulWidget {
  final bool isEnabledOnDevice;
  const BiometricSettingWidget({super.key, required this.isEnabledOnDevice});

  @override
  State<BiometricSettingWidget> createState() => _BiometricSettingWidgetState();
}

class _BiometricSettingWidgetState extends State<BiometricSettingWidget> {
  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final quickUnlockSettings = [
      TextInputSettingsTile(
        title: str.automaticallySignInFor,
        settingKey: 'authGracePeriod',
        initialValue: '60',
        keyboardType: TextInputType.number,
        validator: (String? gracePeriod) {
          if (gracePeriod != null) {
            final number = int.tryParse(gracePeriod);
            if (number != null && number >= 1 && number <= 3600) {
              return null;
            }
          }
          return str.enterNumberBetweenXAndY(1, 3600);
        },
        onChange: (_) async {
          final vaultCubit = BlocProvider.of<VaultCubit>(context);
          final accountCubit = BlocProvider.of<AccountCubit>(context);
          await vaultCubit.disableQuickUnlock();
          final user = accountCubit.currentUserIfIdKnown;
          await vaultCubit.enableQuickUnlock(user, vaultCubit.currentVaultFile?.files.current);
        },
        autovalidateMode: AutovalidateMode.always,
      ),
      TextInputSettingsTile(
        title: str.requireFullPasswordEvery,
        settingKey: 'requireFullPasswordPeriod',
        initialValue: '60',
        keyboardType: TextInputType.number,
        validator: (String? requireFullPasswordPeriod) {
          if (requireFullPasswordPeriod != null) {
            final number = int.tryParse(requireFullPasswordPeriod);
            if (number != null && number >= 1 && number <= 180) {
              return null;
            }
          }
          return str.enterNumberBetweenXAndY(1, 180);
        },
        onChange: (_) async {
          final vaultCubit = BlocProvider.of<VaultCubit>(context);
          final accountCubit = BlocProvider.of<AccountCubit>(context);
          await vaultCubit.disableQuickUnlock();
          final user = accountCubit.currentUserIfIdKnown;
          await vaultCubit.enableQuickUnlock(user, vaultCubit.currentVaultFile?.files.current);
        },
        autovalidateMode: AutovalidateMode.always,
      ),
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 16.0),
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Text(str.quickSignInExplainer(QuickUnlocker.deviceCredentialName)),
              ),
              Visibility(
                visible: !KeeVaultPlatform.isIOS,
                replacement: Column(children: quickUnlockSettings),
                child: SwitchSettingsTile(
                  settingKey: 'biometrics-enabled',
                  title: str.biometricSignIn,
                  onChange: (value) async {
                    final vaultCubit = BlocProvider.of<VaultCubit>(context);
                    try {
                      if (!value) {
                        await vaultCubit.disableQuickUnlock();
                      } else {
                        final user = BlocProvider.of<AccountCubit>(context).currentUserIfIdKnown;
                        await vaultCubit.enableQuickUnlock(user, vaultCubit.currentVaultFile?.files.current);
                      }
                    } on Exception catch (e) {
                      l.e('Exception when changing biometrics setting. Details follow: $e');
                    }
                  },
                  enabled: widget.isEnabledOnDevice,
                  defaultValue: true,
                  childrenIfEnabled: quickUnlockSettings,
                ),
              ),
            ],
          ),
        ),
        Divider(height: 0.0),
      ],
    );
  }
}

class AutofillStatusWidget extends StatefulWidget {
  final bool isEnabled;
  final bool isDeviceQuickUnlockEnabled;
  const AutofillStatusWidget({super.key, required this.isEnabled, required this.isDeviceQuickUnlockEnabled});

  @override
  State<AutofillStatusWidget> createState() => _AutofillStatusWidgetState();
}

class _AutofillStatusWidgetState extends State<AutofillStatusWidget> {
  PackageInfo _packageInfo = PackageInfo(
    appName: 'Unknown',
    packageName: 'Unknown',
    version: 'Unknown',
    buildNumber: 'Unknown',
    buildSignature: 'Unknown',
  );

  // ignore: unused_field
  BaseDeviceInfo? _deviceInfo;
  AndroidDeviceInfo? _androidDeviceInfo;

  @override
  void initState() {
    super.initState();
    unawaited(_initPackageInfo());
    unawaited(_initDeviceInfo());
  }

  Future<void> _initPackageInfo() async {
    final info = await loadAppPackageInfo();
    if (mounted) {
      setState(() {
        _packageInfo = info;
      });
    }
  }

  Future<void> _initDeviceInfo() async {
    final deviceInfoPlugin = DeviceInfoPlugin();
    final deviceInfo = await deviceInfoPlugin.deviceInfo;
    final androidInfo = KeeVaultPlatform.isAndroid ? await deviceInfoPlugin.androidInfo : null;
    if (mounted) {
      setState(() {
        _deviceInfo = deviceInfo;
        _androidDeviceInfo = androidInfo;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 16.0),
          child: Column(
            children: [
              Visibility(
                visible: widget.isEnabled,
                replacement: Text(str.enableAutofillRequired(_packageInfo.appName)),
                child: Text(
                  str.autofillEnabled +
                      (!widget.isDeviceQuickUnlockEnabled && KeeVaultPlatform.isIOS ? str.autofillRequiresQU : ''),
                ),
              ),
              Visibility(
                visible: !widget.isEnabled && KeeVaultPlatform.isAndroid,
                child: FilledButton(
                  child: Text(str.enableAutofill),
                  onPressed: () async {
                    await BlocProvider.of<AutofillCubit>(context).requestEnable();
                  },
                ),
              ),
              Visibility(
                visible: !widget.isEnabled && KeeVaultPlatform.isIOS,
                child: FilledButton(
                  child: Text(str.enableAutofill),
                  onPressed: () async {
                    var autofillCubit = BlocProvider.of<AutofillCubit>(context);
                    await DialogUtils.showSimpleAlertDialog(
                      context,
                      str.enableAutofill,
                      str.enableAutofillIosInstructions(_packageInfo.appName),
                      routeAppend: 'autofill-ios-instructions',
                    );
                    await autofillCubit.refresh();
                  },
                ),
              ),
              Visibility(
                visible: widget.isEnabled && KeeVaultPlatform.isAndroid,
                child: SwitchSettingsTile(
                  settingKey: 'autofillServiceEnableSaving',
                  title: str.offerToSave,
                  defaultValue: true,
                  onChange: (value) async {
                    // We assume the autofill preference's SharedPreferences feature
                    // is in sync to begin with and always specify what the user has
                    // requested from our own preference so in the worst case, the
                    // user will have to toggle the switch a couple of times to
                    // resync and fix any broken behaviour.
                    await BlocProvider.of<AutofillCubit>(context).setSavingPreference(value);
                  },
                ),
              ),
              Visibility(
                visible:
                    widget.isEnabled && KeeVaultPlatform.isAndroid && (_androidDeviceInfo?.version.sdkInt ?? 0) >= 31,
                child: SwitchSettingsTile(
                  settingKey: 'autofillServiceEnableIMEIntegration',
                  title: 'Show in keyboard',
                  defaultValue: true,
                  onChange: (value) async {
                    // We assume the autofill preference's SharedPreferences feature
                    // is in sync to begin with and always specify what the user has
                    // requested from our own preference so in the worst case, the
                    // user will have to toggle the switch a couple of times to
                    // resync and fix any broken behaviour.
                    await BlocProvider.of<AutofillCubit>(context).setIMEIntegrationPreference(value);
                  },
                ),
              ),
              Visibility(
                visible:
                    widget.isEnabled && KeeVaultPlatform.isAndroid && (_androidDeviceInfo?.version.sdkInt ?? 0) >= 33,
                child: SwitchSettingsTile(
                  settingKey: 'autofillServiceEnableFillDialog',
                  title: 'Overlay dialog',
                  subtitle: 'experimental feature',
                  defaultValue: true,
                  onChange: (value) async {
                    // See comment above regarding keeping the plugin's preference in sync.
                    await BlocProvider.of<AutofillCubit>(context).setFillDialogPreference(value);
                  },
                ),
              ),
            ],
          ),
        ),
        Divider(height: 0.0),
      ],
    );
  }
}

/// A settings row with a dropdown at its end. Used instead of the package's DropDownSettingsTile, whose dropdown fills 40%
/// of the screen width and squeezes the title. Here the dropdown is only as wide as its longest label, so the title keeps
/// the rest of the row and wraps on narrow screens, and the menu is as wide as the dropdown.
class _DropdownSettingTile<T> extends StatelessWidget {
  const _DropdownSettingTile({
    required this.title,
    required this.settingKey,
    required this.selected,
    required this.values,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final String settingKey;
  final T selected;
  final Map<T, String> values;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.titleMedium;
    return SettingsContainer(
      children: [
        ValueChangeObserver<T>(
          cacheKey: settingKey,
          defaultValue: selected,
          builder: (context, value, onChanged) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // DropdownButton needs a Material ancestor, and the settings package's container no longer provides one
              Material(
                type: MaterialType.transparency,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: style),
                            if (subtitle != null && subtitle!.isNotEmpty)
                              Text(subtitle!, style: Theme.of(context).textTheme.bodyMedium),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      // Every label is laid out invisibly, so the stack is as wide as the longest label plus the arrow
                      Stack(
                        children: [
                          for (final label in values.values)
                            Visibility(
                              visible: false,
                              maintainSize: true,
                              maintainAnimation: true,
                              maintainState: true,
                              child: Padding(
                                // The button's own start padding (16) and end padding (4), its arrow (24), and some slack
                                padding: const EdgeInsetsDirectional.only(start: 16, end: 48),
                                child: Text(label, style: style),
                              ),
                            ),
                          Positioned.fill(
                            child: DropdownButton<T>(
                              isExpanded: true,
                              isDense: true,
                              style: style,
                              alignment: AlignmentDirectional.centerEnd,
                              underline: const SizedBox.shrink(),
                              borderRadius: BorderRadius.circular(16),
                              value: value,
                              onChanged: (newValue) {
                                if (newValue != null) onChanged(newValue);
                              },
                              items: [
                                for (final entry in values.entries)
                                  DropdownMenuItem<T>(value: entry.key, child: Text(entry.value)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Divider(height: 0, thickness: .5, indent: 20),
            ],
          ),
        ),
      ],
    );
  }
}

/// The same as the settings package's `SettingsScreen` (with `Settings.platform` set) except that its [Scaffold] is not
/// [Scaffold.primary]. That only stops it handling iOS status bar taps: the package builds it under a theme whose
/// platform is Android, where a primary Scaffold registers for status bar taps but does not build the widget that
/// handling needs, so every tap failed an assertion in debug builds (and did nothing in release builds). Its app bar
/// is a sliver in the body, so the other effect of [Scaffold.primary] (the top padding of [Scaffold.appBar]) has
/// nothing to apply to.
class _SettingsScreen extends StatelessWidget {
  const _SettingsScreen({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final platform = Settings.platform;
    return Theme(
      data: platform == null ? theme : theme.copyWith(platform: platform),
      child: Builder(
        builder: (context) => Scaffold(
          primary: false,
          backgroundColor: Theme.of(context).colorScheme.surface,
          body: CustomScrollView(
            slivers: [
              SliverAppBar.large(title: Text(title)),
              SliverSafeArea(
                top: false,
                sliver: SliverPadding(
                  padding: const EdgeInsets.only(top: 8, bottom: 24),
                  sliver: SliverList.list(children: children),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
