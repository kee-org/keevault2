import 'dart:async';

import 'package:fluro/fluro.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/argon2_params.dart';
import 'package:keevault/config/app.dart';
import 'package:keevault/config/environment_config.dart';
import 'package:keevault/config/routes.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/ssh_agent/app/ssh_agent_vault_settings.dart';
import 'package:keevault/urls.dart';
import 'package:keevault/vault_settings/vault_settings.dart';
import 'package:keevault/widgets/bottom.dart';
import 'package:keevault/widgets/coloured_safe_area_widget.dart';
import 'package:keevault/widgets/dialog_utils.dart';
import 'package:matomo_tracker/matomo_tracker.dart';
import 'package:material_ui/material_ui.dart';

/// Where the placeholder warning's "More information" link goes
const placeholderInfoUrl = 'https://forum.kee.pm/t/placeholder-handling/1100';

/// The screen that edits the settings stored inside the open vault ([VaultSettings]), which apply on every device and
/// client. Unlike the app's Settings screen, which saves each change as it is made, this one has an explicit Save button
/// (always visible, disabled until there is something valid to save). See [VaultSettingsForm] for the editing itself.
class VaultSettingsWidget extends StatefulWidget {
  const VaultSettingsWidget({super.key});

  @override
  State<VaultSettingsWidget> createState() => _VaultSettingsWidgetState();
}

class _VaultSettingsWidgetState extends State<VaultSettingsWidget> {
  /// The settings when the screen was opened, which decide whether Custom is offered for the password security boost
  VaultSettings? _initial;

  @override
  void initState() {
    super.initState();
    final file = BlocProvider.of<VaultCubit>(context).currentVaultFile?.files.current;
    if (file != null) {
      _initial = VaultSettings.read(file);
    } else {
      // Not reachable from the UI (the entry point needs a loaded vault) but there is nothing to edit
      WidgetsBinding.instance.addPostFrameCallback((_) => _leave());
    }
  }

  void _leave() {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) Navigator.of(context).removeRoute(route);
  }

  Future<bool> _save(VaultSettings draft, VaultSettings initial) async {
    final str = S.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final vaultCubit = BlocProvider.of<VaultCubit>(context);
    try {
      await vaultCubit.applyVaultSettings(draft, initial: initial);
      messenger.showSnackBar(SnackBar(content: Text(str.vaultSettingsSaved)));
      return true;
    } on VaultSettingsRefused {
      messenger.showSnackBar(SnackBar(content: Text(str.vaultSettingsBusy)));
    } catch (e) {
      l.e('Vault settings screen: save failed: ${e.runtimeType}');
      messenger.showSnackBar(
        SnackBar(content: Text(str.vaultSettingsSaveFailed(e.toString())), duration: const Duration(seconds: 10)),
      );
    }
    return false;
  }

  Future<void> _openChangePassword() async {
    final vaultCubit = BlocProvider.of<VaultCubit>(context);
    if (vaultCubit.beginChangePasswordIfPossible()) {
      await AppConfig.router.navigateTo(context, Routes.changePassword, transition: TransitionType.inFromRight);
    } else {
      final reason = vaultCubit.accountChangeBlockedReason();
      if (reason != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(reason), duration: const Duration(seconds: 8)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final initial = _initial;
    if (initial == null) return const Scaffold();
    return TraceableWidget(
      actionName: 'VaultSettings',
      child: BlocListener<VaultCubit, VaultState>(
        listener: (context, state) {
          // Locked, signed out or otherwise closed: there is nothing left to edit
          if (state is! VaultLoaded) _leave();
        },
        child: BlocBuilder<VaultCubit, VaultState>(
          builder: (context, vaultState) {
            final accountState = BlocProvider.of<AccountCubit>(context).state;
            // The same condition as the change password tile of the Settings screen
            final canChangePassword =
                accountState is AccountLocalOnly || (accountState is AccountChosen && accountState.user.email != null);
            return VaultSettingsForm(
              initial: initial,
              customBoostOffered: VaultKdfSettings.customBoostOffered(
                currentIsCustom: initial.kdf.isCustom,
                stage: EnvironmentConfig.stage,
              ),
              busy: vaultState is! VaultLoaded || VaultCubit.isBusyState(vaultState),
              onSave: _save,
              onOpenImportExport: () async => await AppConfig.router.navigateTo(
                context,
                Routes.importExport,
                transition: TransitionType.inFromRight,
              ),
              onChangePassword: canChangePassword ? _openChangePassword : null,
            );
          },
        ),
      ),
    );
  }
}

/// Edits a draft copy of [initial] and saves it with [onSave] when the user presses Save.
///
/// The Save button is always in the app bar, so that people can tell that this screen works differently from the
/// Settings screen: it is disabled (not hidden) when there is nothing to save, the draft is invalid, the vault is busy
/// or a save is in progress. Going back with unsaved changes asks whether to save, discard or stay.
///
/// Plain widgets over [VaultSettings] only, so that it can be tested without a vault.
class VaultSettingsForm extends StatefulWidget {
  const VaultSettingsForm({
    super.key,
    required this.initial,
    required this.customBoostOffered,
    required this.onSave,
    this.busy = false,
    this.onOpenImportExport,
    this.onChangePassword,
  });

  /// The settings as they are in the vault
  final VaultSettings initial;

  /// Whether Custom is a choice for the password security boost ([VaultKdfSettings.customBoostOffered])
  final bool customBoostOffered;

  /// Saves the draft. Receives the settings the draft was started from (the initial settings, or what was last saved)
  /// too. Returns whether it was saved. Reports failures itself.
  final Future<bool> Function(VaultSettings draft, VaultSettings initial) onSave;

  /// The vault cannot take a change at the moment (it is syncing or saving)
  final bool busy;

  /// Opens the import and export screen. The link is not shown without it.
  final VoidCallback? onOpenImportExport;

  /// Starts a change of the master password. The link is not shown without it.
  final VoidCallback? onChangePassword;

  @override
  State<VaultSettingsForm> createState() => _VaultSettingsFormState();
}

enum _Boost { keep, veryHigh, high, medium, low, veryLow, custom }

class _VaultSettingsFormState extends State<VaultSettingsForm> {
  /// What the draft is compared with: the initial settings, then what was last saved
  late VaultSettings _baseline;
  late VaultSettings _draft;
  bool _saving = false;

  /// The user chose Custom (or the vault already used custom values), so the custom fields stay even if the values
  /// happen to equal a preset
  late bool _customMode;

  /// The custom memory field was edited. Until then the exact stored value is kept, because it may not be whole MiB.
  bool _memoryTouched = false;

  final _name = TextEditingController();
  final _defaultUserName = TextEditingController();
  final _historyItems = TextEditingController();
  final _historySize = TextEditingController();
  final _iterations = TextEditingController();
  final _memory = TextEditingController();
  final _parallelism = TextEditingController();
  final _newOverride = TextEditingController();
  String? _overrideError;

  @override
  void initState() {
    super.initState();
    _baseline = widget.initial;
    _draft = widget.initial;
    _customMode = _draft.kdf.isCustom;
    _name.text = _draft.name;
    _defaultUserName.text = _draft.defaultUserName;
    _historyItems.text = _draft.historyMaxItems.toString();
    _historySize.text = _draft.historyMaxSizeKb.toString();
    _fillCustomFields(_draft.kdf);
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _defaultUserName,
      _historyItems,
      _historySize,
      _iterations,
      _memory,
      _parallelism,
      _newOverride,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fillCustomFields(VaultKdfSettings kdf) {
    _memoryTouched = false;
    if (!kdf.isArgon2) return;
    _iterations.text = kdf.iterations.toString();
    _memory.text = kdf.memoryMiB.toString();
    _parallelism.text = kdf.parallelism.toString();
  }

  void _edit(VaultSettings Function(VaultSettings draft) change) => setState(() => _draft = change(_draft));

  bool get _dirty => _draft != _baseline;

  Set<VaultSettingsField> get _invalid => _draft.invalidFields(initial: _baseline);

  bool get _canSave => _dirty && _invalid.isEmpty && !_saving && !widget.busy;

  Future<bool> _save() async {
    if (!_canSave) return false;
    final draft = _draft.copyWith(name: _draft.name.trim());
    final baseline = _baseline;
    setState(() => _saving = true);
    var saved = false;
    try {
      saved = await widget.onSave(draft, baseline);
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          if (saved) {
            _baseline = draft;
            _draft = draft;
            _name.text = draft.name;
          }
        });
      }
    }
    return saved;
  }

  Future<void> _confirmLeave() async {
    final str = S.of(context);
    final navigator = Navigator.of(context);
    final choice = await showDialog<_LeaveChoice>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(str.vaultSettingsUnsavedTitle),
        content: Text(str.vaultSettingsUnsavedBody),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(_LeaveChoice.stay), child: Text(str.alertCancel)),
          TextButton(onPressed: () => Navigator.of(context).pop(_LeaveChoice.discard), child: Text(str.discard)),
          FilledButton(
            onPressed: _canSave ? () => Navigator.of(context).pop(_LeaveChoice.save) : null,
            child: Text(str.save),
          ),
        ],
      ),
    );
    switch (choice) {
      case _LeaveChoice.discard:
        navigator.pop();
      case _LeaveChoice.save:
        if (await _save()) navigator.pop();
      case _LeaveChoice.stay:
      case null:
        break;
    }
  }

  // ---- Password security boost ----

  _Boost get _boostChoice {
    final kdf = _draft.kdf;
    if (!kdf.isArgon2) return _Boost.keep;
    if (_customMode) return _Boost.custom;
    return switch (kdf.boostLevel) {
      Argon2BoostLevel.veryHigh => _Boost.veryHigh,
      Argon2BoostLevel.high => _Boost.high,
      Argon2BoostLevel.medium => _Boost.medium,
      Argon2BoostLevel.low => _Boost.low,
      Argon2BoostLevel.veryLow => _Boost.veryLow,
      null => _Boost.custom,
    };
  }

  void _chooseBoost(_Boost choice) {
    setState(() {
      switch (choice) {
        case _Boost.keep:
          _customMode = false;
          _draft = _draft.copyWith(kdf: _baseline.kdf);
        case _Boost.custom:
          _customMode = true;
          final start = _draft.kdf.isArgon2 ? _draft.kdf : VaultKdfSettings.preset(Argon2BoostLevel.medium);
          _fillCustomFields(start);
          _draft = _draft.copyWith(kdf: start);
        case _Boost.veryHigh:
          _setPreset(Argon2BoostLevel.veryHigh);
        case _Boost.high:
          _setPreset(Argon2BoostLevel.high);
        case _Boost.medium:
          _setPreset(Argon2BoostLevel.medium);
        case _Boost.low:
          _setPreset(Argon2BoostLevel.low);
        case _Boost.veryLow:
          _setPreset(Argon2BoostLevel.veryLow);
      }
    });
  }

  void _setPreset(Argon2BoostLevel level) {
    _customMode = false;
    final kdf = VaultKdfSettings.preset(level);
    _fillCustomFields(kdf);
    _draft = _draft.copyWith(kdf: kdf);
  }

  void _customChanged() {
    final exactMemory = !_memoryTouched ? _draft.kdf.memoryBytes : null;
    _edit(
      (d) => d.copyWith(
        kdf: VaultKdfSettings.argon2(
          iterations: int.tryParse(_iterations.text) ?? 0,
          memoryBytes: exactMemory ?? (int.tryParse(_memory.text) ?? 0) * CustomKdfLimits.mebibyte,
          parallelism: int.tryParse(_parallelism.text) ?? 0,
        ),
      ),
    );
  }

  // ---- Domain overrides ----

  void _addOverride() {
    final str = S.of(context);
    final domain = registrableDomainOf(_newOverride.text);
    if (domain == null) {
      setState(() => _overrideError = str.vaultSettingsOverrideInvalidDomain);
      return;
    }
    if (_draft.matchedUrlAccuracyOverrides.containsKey(domain)) {
      setState(() => _overrideError = str.vaultSettingsOverrideDuplicate(domain));
      return;
    }
    _newOverride.clear();
    setState(() => _overrideError = null);
    _edit(
      (d) =>
          d.copyWith(matchedUrlAccuracyOverrides: {...d.matchedUrlAccuracyOverrides, domain: d.defaultMatchAccuracy}),
    );
  }

  void _setOverride(String domain, MatchAccuracy accuracy) =>
      _edit((d) => d.copyWith(matchedUrlAccuracyOverrides: {...d.matchedUrlAccuracyOverrides, domain: accuracy}));

  void _removeOverride(String domain) =>
      _edit((d) => d.copyWith(matchedUrlAccuracyOverrides: {...d.matchedUrlAccuracyOverrides}..remove(domain)));

  // ---- Build ----

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final lead = wideAppBarLeading(context);
    final invalid = _invalid;
    return PopScope(
      canPop: !_dirty && !_saving,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop || _saving) return;
        await _confirmLeave();
      },
      child: ColouredSafeArea(
        child: Scaffold(
          appBar: AppBar(
            leading: lead.leading,
            leadingWidth: lead.leadingWidth,
            title: Text(str.vaultSettingsTitle(_baseline.name), maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: [
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 16),
                // Always shown, so that it is clear that this screen is not saved as you go like the Settings screen
                child: FilledButton(onPressed: _canSave ? _save : null, child: Text(str.save.toUpperCase())),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Column(
              children: [
                if (_saving) const LinearProgressIndicator(),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 32),
                    children: [
                      ..._vaultSection(str, invalid),
                      ..._historySection(str, invalid),
                      ..._generatorSection(str),
                      ..._sshSection(str),
                      ..._matchingSection(str),
                      ..._placeholderSection(str),
                      ..._boostSection(str),
                      ..._relatedSection(str),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _section(String title, List<Widget> children) => SettingsGroup(
    title: title,
    children: [
      // The group paints a coloured card, so list tiles in it need a Material of their own to draw their ink on
      Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ],
  );

  Widget _field({
    required TextEditingController controller,
    required String label,
    String? helper,
    String? error,
    bool numeric = false,
    required ValueChanged<String> onChanged,
    Key? fieldKey,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: TextField(
      key: fieldKey,
      controller: controller,
      keyboardType: numeric ? TextInputType.number : TextInputType.text,
      inputFormatters: numeric ? [FilteringTextInputFormatter.digitsOnly] : null,
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        helperMaxLines: 3,
        errorText: error,
        errorMaxLines: 3,
        border: const OutlineInputBorder(),
      ),
      onChanged: onChanged,
    ),
  );

  Widget _note(String text, {IconData? icon, Color? color}) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icon != null) ...[Icon(icon, size: 20, color: color), const SizedBox(width: 8)],
        Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium)),
      ],
    ),
  );

  List<Widget> _vaultSection(S str, Set<VaultSettingsField> invalid) => [
    _section(str.vaultSettingsSectionVault, [
      _field(
        fieldKey: const ValueKey('vault-settings-name'),
        controller: _name,
        label: str.vaultSettingsName,
        error: invalid.contains(VaultSettingsField.name) ? str.this_field_required : null,
        onChanged: (t) => _edit((d) => d.copyWith(name: t)),
      ),
      _field(
        fieldKey: const ValueKey('vault-settings-default-username'),
        controller: _defaultUserName,
        label: str.vaultSettingsDefaultUserName,
        helper: str.vaultSettingsDefaultUserNameHelper,
        onChanged: (t) => _edit((d) => d.copyWith(defaultUserName: t)),
      ),
    ]),
  ];

  List<Widget> _historySection(S str, Set<VaultSettingsField> invalid) => [
    _section(str.vaultSettingsSectionHistory, [
      SwitchListTile(
        key: const ValueKey('vault-settings-bin'),
        title: Text(str.vaultSettingsUseBin),
        subtitle: _draft.recycleBinEnabled ? null : Text(str.vaultSettingsBinOffNote),
        value: _draft.recycleBinEnabled,
        onChanged: (v) => _edit((d) => d.copyWith(recycleBinEnabled: v)),
      ),
      _field(
        fieldKey: const ValueKey('vault-settings-history-items'),
        controller: _historyItems,
        label: str.vaultSettingsHistoryMaxItems,
        numeric: true,
        error: invalid.contains(VaultSettingsField.historyMaxItems)
            ? str.enterNumberBetweenXAndY(
                VaultSettingsLimits.historyMaxItemsMin,
                VaultSettingsLimits.historyMaxItemsMax,
              )
            : null,
        onChanged: (t) => _edit((d) => d.copyWith(historyMaxItems: int.tryParse(t) ?? 0)),
      ),
      _field(
        fieldKey: const ValueKey('vault-settings-history-size'),
        controller: _historySize,
        label: str.vaultSettingsHistoryMaxSize,
        numeric: true,
        error: invalid.contains(VaultSettingsField.historyMaxSize)
            ? str.enterNumberBetweenXAndY(
                VaultSettingsLimits.historyMaxSizeKbMin,
                VaultSettingsLimits.historyMaxSizeKbMax,
              )
            : null,
        onChanged: (t) => _edit((d) => d.copyWith(historyMaxSizeKb: int.tryParse(t) ?? 0)),
      ),
    ]),
  ];

  // The SSH agent's vault-wide settings. Shown on every platform: other devices that open the vault may run the agent.
  List<Widget> _sshSection(S str) => [
    _section(str.sshAgentVaultSection, [
      SwitchListTile(
        key: const ValueKey('vault-settings-ssh-always-confirm'),
        title: Text(str.sshAgentAlwaysConfirmTitle),
        subtitle: Text(str.sshAgentAlwaysConfirmExplainer),
        isThreeLine: true,
        value: _draft.sshAlwaysConfirm,
        onChanged: (v) => _edit((d) => d.copyWith(sshAlwaysConfirm: v)),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Text(str.sshAgentDefaultApprovalTitle, style: Theme.of(context).textTheme.titleMedium),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Text(str.sshAgentDefaultApprovalExplainer, style: Theme.of(context).textTheme.bodyMedium),
      ),
      for (final mode in SshVaultApprovalDefault.values)
        RadioListTile<SshVaultApprovalDefault>(
          key: ValueKey('vault-settings-ssh-approval-${mode.storageName}'),
          title: Text(_sshApprovalLabel(str, mode)),
          value: mode,
          groupValue: _draft.sshDefaultApproval,
          onChanged: (value) {
            if (value != null) _edit((d) => d.copyWith(sshDefaultApproval: value));
          },
        ),
      if (_draft.sshDefaultApproval == SshVaultApprovalDefault.neverAsk)
        _note(str.sshAgentApprovalNeverWarning, icon: Icons.warning_amber, color: Theme.of(context).colorScheme.error),
    ]),
  ];

  String _sshApprovalLabel(S str, SshVaultApprovalDefault mode) => switch (mode) {
    SshVaultApprovalDefault.eachDevice => str.sshAgentApprovalEachDevice,
    SshVaultApprovalDefault.askEveryTime => str.sshAgentApprovalAskEveryTime,
    SshVaultApprovalDefault.rememberUntilLock => str.sshAgentApprovalRemember,
    SshVaultApprovalDefault.neverAsk => str.sshAgentApprovalNever,
  };

  List<Widget> _generatorSection(S str) => [
    _section(str.vaultSettingsSectionGenerator, [
      SwitchListTile(
        key: const ValueKey('vault-settings-backup-generated-passwords'),
        title: Text(str.vaultSettingsBackupGeneratedPasswords),
        subtitle: Text(str.vaultSettingsBackupGeneratedPasswordsExplainer),
        isThreeLine: true,
        value: _draft.backupGeneratedPasswords,
        onChanged: (v) => _edit((d) => d.copyWith(backupGeneratedPasswords: v)),
      ),
    ]),
  ];

  String _accuracyLabel(S str, MatchAccuracy accuracy) => switch (accuracy) {
    MatchAccuracy.Domain => str.domain,
    MatchAccuracy.Hostname => str.hostname,
    MatchAccuracy.Exact => str.exact,
  };

  String _accuracyExplainer(S str, MatchAccuracy accuracy) => switch (accuracy) {
    MatchAccuracy.Domain => str.minimumMatchAccuracyDomainExplainer,
    MatchAccuracy.Hostname => str.minimumMatchAccuracyHostnameExplainer,
    MatchAccuracy.Exact => str.minimumMatchAccuracyExactExplainer,
  };

  // The order of the stored enum is the reverse of the order that suits people
  static const _accuracyOrder = [MatchAccuracy.Domain, MatchAccuracy.Hostname, MatchAccuracy.Exact];

  List<Widget> _matchingSection(S str) {
    final theme = Theme.of(context);
    final overrides = _draft.matchedUrlAccuracyOverrides.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    return [
      _section(str.vaultSettingsSectionMatching, [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(str.minURLMatchAccuracy, style: theme.textTheme.titleMedium),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(str.defaultForNewEntries, style: theme.textTheme.bodyMedium),
        ),
        for (final accuracy in _accuracyOrder)
          RadioListTile<MatchAccuracy>(
            key: ValueKey('vault-settings-accuracy-${accuracy.name}'),
            title: Text(_accuracyLabel(str, accuracy)),
            subtitle: Text(_accuracyExplainer(str, accuracy)),
            value: accuracy,
            groupValue: _draft.defaultMatchAccuracy,
            onChanged: (value) {
              if (value != null) _edit((d) => d.copyWith(defaultMatchAccuracy: value));
            },
          ),
        if (_draft.defaultMatchAccuracy == MatchAccuracy.Exact) _note(str.minURLMatchAccuracyExactWarning),
        const Divider(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(str.vaultSettingsOverrides, style: theme.textTheme.titleMedium),
        ),
        _note(str.vaultSettingsOverridesExplainer),
        if (overrides.isEmpty) _note(str.vaultSettingsOverridesEmpty),
        for (final override in overrides)
          Padding(
            key: ValueKey('vault-settings-override-${override.key}'),
            padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
            child: Row(
              children: [
                Expanded(child: Text(override.key, overflow: TextOverflow.ellipsis)),
                const SizedBox(width: 8),
                DropdownButton<MatchAccuracy>(
                  value: override.value,
                  underline: const SizedBox.shrink(),
                  onChanged: (value) {
                    if (value != null) _setOverride(override.key, value);
                  },
                  items: [
                    for (final accuracy in _accuracyOrder)
                      DropdownMenuItem(value: accuracy, child: Text(_accuracyLabel(str, accuracy))),
                  ],
                ),
                IconButton(
                  icon: const Icon(Icons.delete),
                  tooltip: str.vaultSettingsRemoveOverride(override.key),
                  onPressed: () => _removeOverride(override.key),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('vault-settings-new-override'),
                  controller: _newOverride,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    labelText: str.vaultSettingsAddOverrideDomain,
                    errorText: _overrideError,
                    errorMaxLines: 3,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) {
                    if (_overrideError != null) setState(() => _overrideError = null);
                  },
                  onSubmitted: (_) => _addOverride(),
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: FilledButton.tonal(
                  key: const ValueKey('vault-settings-add-override'),
                  onPressed: _addOverride,
                  child: Text(str.add),
                ),
              ),
            ],
          ),
        ),
      ]),
    ];
  }

  List<Widget> _placeholderSection(S str) {
    if (!_draft.showPlaceholderOption) return const [];
    final theme = Theme.of(context);
    return [
      _section(str.vaultSettingsSectionPlaceholders, [
        SwitchListTile(
          key: const ValueKey('vault-settings-placeholders'),
          title: Text(str.vaultSettingsPlaceholdersSwitch),
          value: _draft.placeholdersEnabled,
          onChanged: (v) => _edit((d) => d.copyWith(placeholdersEnabled: v)),
        ),
        if (_draft.placeholdersEnabled) ...[
          _note(str.vaultSettingsPlaceholdersWarning, icon: Icons.warning_amber, color: theme.colorScheme.error),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: TextButton.icon(
                icon: const Icon(Icons.open_in_new),
                label: Text(str.vaultSettingsPlaceholdersMoreInfo),
                onPressed: () => unawaited(DialogUtils.openUrl(placeholderInfoUrl)),
              ),
            ),
          ),
        ],
      ]),
    ];
  }

  String _boostLabel(S str, _Boost boost) => switch (boost) {
    _Boost.keep => str.vaultSettingsBoostKeepAes,
    _Boost.veryHigh => str.vaultSettingsBoostVeryHigh,
    _Boost.high => str.vaultSettingsBoostHigh,
    _Boost.medium => str.vaultSettingsBoostMedium,
    _Boost.low => str.vaultSettingsBoostLow,
    _Boost.veryLow => str.vaultSettingsBoostVeryLow,
    _Boost.custom => str.vaultSettingsBoostCustom,
  };

  List<Widget> _boostSection(S str) {
    final theme = Theme.of(context);
    final kdf = _draft.kdf;
    final choice = _boostChoice;
    // What the vault has now decides what can be offered, so that a vault that is not Argon2 (and can't be shown
    // as a level) is not forced into one
    final readOnlyOther = _baseline.kdf.type == VaultKdfType.other;
    final choices = [
      if (_baseline.kdf.type == VaultKdfType.aes) _Boost.keep,
      _Boost.veryHigh,
      _Boost.high,
      _Boost.medium,
      _Boost.low,
      _Boost.veryLow,
      // Never missing while it is the current choice, whatever the caller says
      if (widget.customBoostOffered || choice == _Boost.custom) _Boost.custom,
    ];
    final issues = kdf.customIssues;
    final veryHigh = Argon2BoostLevel.veryHigh.params;
    final stronger =
        kdf.isArgon2 && issues.isEmpty && kdf.memoryBytes! * kdf.iterations! > veryHigh.memory * veryHigh.iterations;
    return [
      _section(str.vaultSettingsSectionBoost, [
        _note(str.vaultSettingsBoostExplanation),
        if (readOnlyOther)
          _note(str.vaultSettingsBoostOther)
        else ...[
          if (_baseline.kdf.type == VaultKdfType.aes)
            _note(
              _baseline.kdf.aesRounds == null
                  ? str.vaultSettingsBoostAesUnknownRounds
                  : str.vaultSettingsBoostAes(_baseline.kdf.aesRounds!),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: InputDecorator(
              decoration: InputDecoration(labelText: str.vaultSettingsBoostLevel, border: const OutlineInputBorder()),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<_Boost>(
                  key: const ValueKey('vault-settings-boost'),
                  isExpanded: true,
                  isDense: true,
                  value: choice,
                  onChanged: (value) {
                    if (value != null) _chooseBoost(value);
                  },
                  items: [for (final c in choices) DropdownMenuItem(value: c, child: Text(_boostLabel(str, c)))],
                ),
              ),
            ),
          ),
          if (kdf.isArgon2 && issues.isEmpty)
            _note(
              str.vaultSettingsBoostParams(
                kdf.iterations!,
                kdf.memoryBytes! ~/ CustomKdfLimits.mebibyte,
                kdf.parallelism!,
              ),
            ),
          if (choice == _Boost.custom) ...[
            _field(
              fieldKey: const ValueKey('vault-settings-kdf-iterations'),
              controller: _iterations,
              label: str.vaultSettingsBoostIterations,
              numeric: true,
              error: issues.contains(CustomKdfIssue.iterations)
                  ? str.enterNumberBetweenXAndY(CustomKdfLimits.minIterations, CustomKdfLimits.maxIterations)
                  : null,
              onChanged: (_) => _customChanged(),
            ),
            _field(
              fieldKey: const ValueKey('vault-settings-kdf-memory'),
              controller: _memory,
              label: str.vaultSettingsBoostMemory,
              numeric: true,
              error: issues.contains(CustomKdfIssue.memory)
                  ? str.enterNumberBetweenXAndY(CustomKdfLimits.minMemoryMiB, CustomKdfLimits.maxMemoryMiB)
                  : null,
              onChanged: (_) {
                _memoryTouched = true;
                _customChanged();
              },
            ),
            _field(
              fieldKey: const ValueKey('vault-settings-kdf-parallelism'),
              controller: _parallelism,
              label: str.vaultSettingsBoostParallelism,
              numeric: true,
              error: issues.contains(CustomKdfIssue.parallelism)
                  ? str.enterNumberBetweenXAndY(CustomKdfLimits.minParallelism, CustomKdfLimits.maxParallelism)
                  : null,
              onChanged: (_) => _customChanged(),
            ),
            if (stronger)
              _note(str.vaultSettingsBoostCustomWarning, icon: Icons.warning_amber, color: theme.colorScheme.error),
          ],
          if (choice != _Boost.keep) _note(str.vaultSettingsBoostAutoExplanation),
        ],
      ]),
    ];
  }

  List<Widget> _relatedSection(S str) {
    final importExport = widget.onOpenImportExport;
    final changePassword = widget.onChangePassword;
    if (importExport == null && changePassword == null) return const [];
    return [
      _section(str.vaultSettingsSectionRelated, [
        if (importExport != null) SimpleSettingsTile(title: str.importExport, onTap: importExport),
        if (changePassword != null)
          SimpleSettingsTile(title: str.changePassword, subtitle: str.changePasswordDetail, onTap: changePassword),
      ]),
    ];
  }
}

enum _LeaveChoice { stay, discard, save }
