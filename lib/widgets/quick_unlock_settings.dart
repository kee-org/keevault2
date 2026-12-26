import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:material_ui/material_ui.dart';

import '../credentials/quick_unlock/polkit_policy_setup.dart';
import '../credentials/quick_unlock/polkit_authority.dart' show polkitQuickUnlockActionId;
import '../credentials/quick_unlock/quick_unlock_backend.dart';
import '../credentials/quick_unlocker.dart';
import '../cubit/account_cubit.dart';
import '../cubit/vault_cubit.dart';
import '../generated/l10n.dart';
import '../logging/logger.dart';

/// The quick sign-in settings for the platforms whose quick unlock needs an enrolment (web, Windows, Linux). The user
/// turns it on here, which prompts (see [VaultCubit.enrolQuickUnlock]). The OS-gated store uses
/// [BiometricSettingWidget] instead.
class DeviceQuickUnlockSettings extends StatefulWidget {
  const DeviceQuickUnlockSettings({super.key});

  @override
  State<DeviceQuickUnlockSettings> createState() => _DeviceQuickUnlockSettingsState();
}

class _DeviceQuickUnlockSettingsState extends State<DeviceQuickUnlockSettings> {
  bool _loaded = false;
  bool _busy = false;
  QuickUnlockProbe _probe = const QuickUnlockProbe(QuickUnlockAvailability.unavailable);
  bool _enrolled = false;
  bool _canInstallPolicy = false;

  /// The outcome of the last action, shown in the group itself (a SnackBar from this page did not appear in the web
  /// e2e run, and a message that stays is easier to read and reach with a screen reader).
  String? _notice;
  bool _noticeIsError = true;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final quickUnlocker = BlocProvider.of<VaultCubit>(context).quickUnlocker;
    final probe = await quickUnlocker.probe();
    final enrolled = await quickUnlocker.isEnrolled();
    final canInstall = probe.reason == QuickUnlockReason.noPolicy && await canInstallPolkitPolicy();
    if (!mounted) return;
    setState(() {
      _probe = probe;
      _enrolled = enrolled;
      _canInstallPolicy = canInstall;
      _loaded = true;
    });
  }

  void _message(String text, {bool error = true}) {
    setState(() {
      _notice = text;
      _noticeIsError = error;
    });
  }

  void _clearNotice() {
    if (_notice != null) setState(() => _notice = null);
  }

  /// Turns quick sign-in on. The enrolment is started synchronously from the button press, because on the web the
  /// WebAuthn ceremony needs the user gesture.
  void _turnOn() {
    _clearNotice();
    final vaultCubit = BlocProvider.of<VaultCubit>(context);
    if (vaultCubit.currentVaultFile == null) {
      _message(S.of(context).quickUnlockNeedsOpenVault);
      return;
    }
    final user = BlocProvider.of<AccountCubit>(context).currentUserIfIdKnown;
    setState(() => _busy = true);
    unawaited(_finishTurnOn(vaultCubit.enrolQuickUnlock(user)));
  }

  Future<void> _finishTurnOn(Future<void> enrolment) async {
    try {
      await enrolment;
    } on QuickUnlockException catch (e) {
      if (mounted) _message(_enrolFailureText(e));
    } on Exception catch (e) {
      l.e('Quick sign-in could not be turned on (${e.runtimeType})');
      if (mounted) _message(S.of(context).quickUnlockReasonError);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _refresh();
  }

  String _enrolFailureText(QuickUnlockException e) {
    final str = S.of(context);
    if (e.isCancelled) return str.quickUnlockEnrolCancelled;
    if (e.reason == QuickUnlockReason.prfFailed) return str.quickUnlockReasonPrfFailed(str.quickUnlockCredentialName);
    return _reasonText(e.reason);
  }

  Future<void> _turnOff() async {
    _clearNotice();
    final vaultCubit = BlocProvider.of<VaultCubit>(context);
    setState(() => _busy = true);
    try {
      await vaultCubit.disableQuickUnlock();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _refresh();
  }

  Future<void> _installPolicy() async {
    _clearNotice();
    setState(() => _busy = true);
    final installed = await installPolkitPolicy();
    if (!mounted) return;
    setState(() => _busy = false);
    if (!installed) _message(S.of(context).quickUnlockPolicyInstallFailed);
    await _refresh();
  }

  Future<void> _copyPolicy() async {
    await Clipboard.setData(ClipboardData(text: polkitPolicyXml));
    if (mounted) _message(S.of(context).quickUnlockPolicyCopied, error: false);
  }

  String _explainer(S str, String kind) {
    switch (kind) {
      case 'webauthn-prf':
        return str.quickUnlockExplainerWeb(Uri.base.host);
      case 'windows-hello':
        return str.quickUnlockExplainerWindows;
      case 'polkit-session':
        return str.quickUnlockExplainerLinux;
    }
    return '';
  }

  /// The message for a reason that is not one of the ones with extra arguments.
  String _reasonText(String reason) {
    final str = S.of(context);
    final kind = QuickUnlocker().kind;
    switch (reason) {
      case QuickUnlockReason.noAuthenticator:
        return kind == 'windows-hello'
            ? str.quickUnlockReasonNoAuthenticatorWindows
            : str.quickUnlockReasonNoAuthenticatorWeb;
      case QuickUnlockReason.noPrf:
        return str.quickUnlockReasonNoPrf;
      case QuickUnlockReason.prfFailed:
        return str.quickUnlockReasonPrfFailed(str.quickUnlockCredentialName);
      case QuickUnlockReason.noPolicy:
        return str.quickUnlockReasonNoPolicy;
      case QuickUnlockReason.flatpak:
        return str.quickUnlockReasonFlatpak(polkitPolicyDestination);
      case QuickUnlockReason.unprotectedMemory:
        return str.quickUnlockReasonUnprotectedMemory;
      case QuickUnlockReason.policyPermissive:
        return str.quickUnlockReasonPolicyPermissive(polkitQuickUnlockActionId);
      case QuickUnlockReason.recordUntrusted:
        return str.quickUnlockRecordUntrusted;
      case QuickUnlockReason.notActiveTab:
        return str.quickUnlockReasonNotActiveTab;
    }
    return str.quickUnlockReasonError;
  }

  Widget _unavailable(S str) {
    final theme = Theme.of(context);
    final reason = _probe.reason;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_reasonText(reason), style: theme.textTheme.bodyMedium),
        if (reason == QuickUnlockReason.noPolicy && _canInstallPolicy)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: FilledButton(
              onPressed: _busy ? null : () => unawaited(_installPolicy()),
              child: Text(str.quickUnlockInstallPolicy),
            ),
          ),
        if (reason == QuickUnlockReason.flatpak)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextButton(onPressed: () => unawaited(_copyPolicy()), child: Text(str.quickUnlockCopyPolicy)),
          ),
      ],
    );
  }

  Widget _available(S str) {
    final on = _enrolled && (Settings.getValue<bool>('biometrics-enabled') ?? true);
    final vaultCubit = BlocProvider.of<VaultCubit>(context);
    final accountCubit = BlocProvider.of<AccountCubit>(context);
    final theme = Theme.of(context);
    final untrusted = on && vaultCubit.quickUnlocker.lastWriteFailure == QuickUnlockReason.recordUntrusted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(on ? str.quickUnlockIsOn : str.quickUnlockIsOff, style: theme.textTheme.bodyMedium),
        if (untrusted)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _reasonText(QuickUnlockReason.recordUntrusted),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: on
              ? OutlinedButton(
                  onPressed: _busy ? null : () => unawaited(_turnOff()),
                  child: Text(str.quickUnlockTurnOff),
                )
              : FilledButton(onPressed: _busy ? null : _turnOn, child: Text(str.quickUnlockTurnOn)),
        ),
        if (on)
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
            // Re-stores the credentials with the new period. Unlike the OS-gated store this must not disable first:
            // that would delete the enrolment, and it cannot be enrolled again without the user's gesture.
            onChange: (_) async {
              await vaultCubit.enableQuickUnlock(
                accountCubit.currentUserIfIdKnown,
                vaultCubit.currentVaultFile?.files.current,
              );
            },
            autovalidateMode: AutovalidateMode.always,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final kind = QuickUnlocker().kind;
    final Widget content;
    if (!_loaded) {
      content = const LinearProgressIndicator();
    } else {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_explainer(str, kind), style: Theme.of(context).textTheme.bodyMedium),
          if (_busy) const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: LinearProgressIndicator()),
          const SizedBox(height: 8),
          _probe.isAvailable ? _available(str) : _unavailable(str),
          if (_notice != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _notice!,
                style: TextStyle(color: _noticeIsError ? Theme.of(context).colorScheme.error : null),
              ),
            ),
        ],
      );
    }
    return Column(
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 16.0), child: content),
        const Divider(height: 0.0),
      ],
    );
  }
}
