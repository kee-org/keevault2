import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:keevault/credentials/quick_unlock/quick_unlock_backend.dart';
import 'package:keevault/credentials/quick_unlocker.dart';

import '../config/platform.dart';
import '../generated/l10n.dart';
import '../logging/logger.dart';
import 'centered_max_width.dart';

typedef SubmitCallback = Future<void> Function(String string);
typedef BiometricCallback = Future<bool> Function();
typedef ApproveFromPhoneCallback = Future<void> Function();

/// The password last submitted on a password screen, so that the screen can offer it again after it was wrong: a
/// typo can then be fixed instead of the whole password typed again. The screen is replaced by a progress indicator
/// while the password is checked, so its own field cannot keep it. Held in memory only, by the page that shows the
/// screen, and forgotten once the vault opens or that page goes away.
class PasswordAttempt {
  String? _value;

  void remember(String value) => _value = value;

  void forget() => _value = null;

  /// The password to offer again: only when the screen is showing because that password was not accepted.
  String? retryValue({required bool failed}) => failed ? _value : null;
}

class VaultPasswordCredentialsWidget extends StatefulWidget {
  const VaultPasswordCredentialsWidget({
    super.key,
    required this.reason,
    required this.onSubmit,
    this.forceBiometric,
    required this.showError,
    this.quStatus = QUStatus.unknown,
    this.failedPassword,
    this.onApproveFromPhone,
  });

  final String reason;
  final bool showError;
  final SubmitCallback onSubmit;
  final BiometricCallback? forceBiometric;
  final QUStatus quStatus;

  /// The password that was just tried and not accepted. The field starts with it, hidden and all selected, so typing
  /// replaces it and moving the cursor (or tapping in the field) keeps it for a correction.
  final String? failedPassword;

  /// When set, a button under the others asks the user's phone to approve this sign-in instead of typing the password.
  final ApproveFromPhoneCallback? onApproveFromPhone;

  @override
  State<VaultPasswordCredentialsWidget> createState() => _VaultPasswordCredentialsWidgetState();
}

class _VaultPasswordCredentialsWidgetState extends State<VaultPasswordCredentialsWidget> {
  final _formKey = GlobalKey<FormState>();
  String? submittedValue;
  bool _showBiometricSigninButton = false;
  bool password1Obscured = true;
  bool _quickUnlockFailed = false;

  /// A password is being checked. Further submits are ignored until it is done: a second Enter or tap can arrive
  /// before the progress indicator replaces this screen, for example while the check keeps a slow browser busy.
  bool _submitting = false;

  /// The user has edited the password since it was rejected, so the error no longer describes what is in the field.
  bool _errorDismissed = false;
  late final TextEditingController _controller;

  static TextEditingValue _offer(String failed) => TextEditingValue(
    text: failed,
    selection: TextSelection(baseOffset: 0, extentOffset: failed.length),
  );

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController.fromValue(_offer(widget.failedPassword ?? ''));
    unawaited(_detectBiometrics());
  }

  @override
  void didUpdateWidget(VaultPasswordCredentialsWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Usually a progress indicator replaces this screen while a password is checked, and a failure builds a new one.
    // If it is kept instead, a password that has just failed is offered here too. Otherwise the text is left alone:
    // it may be what the user is typing.
    final failed = widget.failedPassword;
    if (failed != null && failed != oldWidget.failedPassword) {
      _controller.value = _offer(failed);
      _errorDismissed = false;
    }
    if (widget.showError && !oldWidget.showError) {
      _errorDismissed = false;
    }
  }

  Future<void> _submit(String password) async {
    if (_submitting) return;
    // If this attempt fails and this field is kept, the error must show again
    setState(() {
      _submitting = true;
      _errorDismissed = false;
    });
    try {
      await widget.onSubmit(password);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _detectBiometrics() async {
    final hide =
        widget.forceBiometric == null ||
        widget.quStatus == QUStatus.mapAvailable ||
        widget.quStatus == QUStatus.unavailable ||
        !(Settings.getValue<bool>('biometrics-enabled') ?? true) ||
        !(await QuickUnlocker().supportsBiometricKeyStore()) ||
        widget.quStatus == QUStatus.mapAvailable ||
        widget.quStatus == QUStatus.unavailable;
    setState(() {
      _showBiometricSigninButton = !hide;
    });
  }

  /// The label of the quick unlock button, which names what the platform asks for.
  String _biometricLabel(S str) {
    switch (QuickUnlocker().kind) {
      case 'webauthn-prf':
        return str.quickUnlockButtonDevice;
      case 'windows-hello':
        return str.quickUnlockButtonWindowsHello;
      case 'polkit-session':
        return str.quickUnlockButtonSystem;
    }
    return str.unlock_with_biometrics;
  }

  /// After a failed quick unlock button press on a backend that reads only on a user action, says so (a cancelled
  /// prompt is not a failure).
  void _noteFailedQuickUnlock() {
    final quickUnlocker = QuickUnlocker();
    final reason = quickUnlocker.lastReadFailure;
    if (!quickUnlocker.readNeedsUserAction || reason == null || reason == QuickUnlockReason.cancelled) return;
    if (mounted) setState(() => _quickUnlockFailed = true);
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    // Nothing is stored for quick unlock. On Linux that is how every start begins, so it is not shown as an error.
    final needsPassword = widget.showError && widget.quStatus == QUStatus.mapAvailable;
    final expectedAtStart = needsPassword && QuickUnlocker().kind == 'polkit-session';
    return CenteredMaxWidth(
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Text(widget.reason, style: theme.textTheme.titleLarge),
            ),
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  TextFormField(
                    controller: _controller,
                    obscureText: password1Obscured,
                    autofillHints: KeeVaultPlatform.isIOS ? [AutofillHints.oneTimeCode] : null,
                    enableSuggestions: false,
                    autocorrect: false,
                    spellCheckConfiguration: SpellCheckConfiguration.disabled(),
                    decoration: InputDecoration(
                      border: OutlineInputBorder(),
                      hintText: str.enter_your_account_password,
                      labelText: str.password,
                      errorText: widget.showError && !_errorDismissed && !expectedAtStart
                          ? (widget.quStatus == QUStatus.mapAvailable ? str.biometricsMaybeExpired : str.tryAgain)
                          : null,
                      suffixIcon: IconButton(
                        icon: Icon(password1Obscured ? Icons.visibility : Icons.visibility_off),
                        onPressed: () {
                          setState(() {
                            password1Obscured = !password1Obscured;
                          });
                        },
                      ),
                    ),
                    autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                    onChanged: (_) {
                      if (widget.showError && !_errorDismissed) setState(() => _errorDismissed = true);
                    },
                    validator: (value) {
                      if (value?.isEmpty ?? false) {
                        return str.this_field_required;
                      }
                      return null;
                    },
                    onSaved: (String? value) {
                      submittedValue = value;
                    },
                    onFieldSubmitted: (value) async {
                      if (!_submitting && _formKey.currentState!.validate()) {
                        await _submit(value);
                      }
                    },
                    autofocus: true,
                    keyboardType: TextInputType.visiblePassword,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: FilledButton(
                      onPressed: _submitting
                          ? null
                          : () async {
                              if (_formKey.currentState!.validate()) {
                                _formKey.currentState!.save();
                                await _submit(submittedValue!);
                              }
                            },
                      child: Text(str.unlock),
                    ),
                  ),
                ],
              ),
            ),
            needsPassword
                ? Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Text(
                      expectedAtStart
                          ? str.quickUnlockPasswordAfterStart
                          : str.biometricsErrorExplanation(QuickUnlocker.deviceCredentialName),
                    ),
                  )
                : SizedBox.shrink(),
            _showBiometricSigninButton
                ? Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      children: [
                        OutlinedButton.icon(
                          onPressed: () async {
                            setState(() => _quickUnlockFailed = false);
                            if (!await widget.forceBiometric!()) {
                              l.w('Failed to force biometric signin');
                              _noteFailedQuickUnlock();
                            }
                          },
                          label: Text(_biometricLabel(str)),
                          icon: Icon(QuickUnlocker().kind == 'os' ? Icons.fingerprint : Icons.lock_open),
                        ),
                        if (_quickUnlockFailed)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              str.quickUnlockUnlockFailed,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: theme.colorScheme.error),
                            ),
                          ),
                      ],
                    ),
                  )
                : SizedBox.shrink(),
            if (widget.onApproveFromPhone != null)
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: TextButton.icon(
                  onPressed: () async => await widget.onApproveFromPhone!(),
                  icon: Icon(Icons.phone_iphone),
                  label: Text(str.deviceApprovalRequestButton),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
