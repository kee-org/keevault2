import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../account/account_reset_service.dart';
import '../cubit/account_cubit.dart';
import '../cubit/vault_cubit.dart';
import '../config/app.dart';
import '../config/routes.dart';
import '../generated/l10n.dart';
import '../logging/logger.dart';
import 'coloured_safe_area_widget.dart';
import 'dialog_utils.dart';
import 'password_strength.dart';

/// Last step of an account reset, reached from the link in the reset email: choose the new password.
class AccountResetConfirmWidget extends StatefulWidget {
  const AccountResetConfirmWidget({super.key, required this.email, required this.authToken});

  final String email;

  /// A secret that authorises the reset. Never log it.
  final String authToken;

  @override
  State<AccountResetConfirmWidget> createState() => _AccountResetConfirmWidgetState();
}

class _AccountResetConfirmWidgetState extends State<AccountResetConfirmWidget> {
  final _formKey = GlobalKey<FormState>();
  final _password1 = TextEditingController();
  final _password2 = TextEditingController();
  bool _agreed = false;
  bool _working = false;
  bool _obscured = true;
  String? _error;

  @override
  void dispose() {
    _password1.dispose();
    _password2.dispose();
    super.dispose();
  }

  Future<void> _reset() async {
    if (!(_formKey.currentState?.validate() ?? false) || !_agreed) return;
    final str = S.of(context);
    final resetService = RepositoryProvider.of<AccountResetService>(context);
    final vaultCubit = BlocProvider.of<VaultCubit>(context);
    final accountCubit = BlocProvider.of<AccountCubit>(context);
    final password = _password1.text;
    setState(() {
      _working = true;
      _error = null;
    });
    final outcome = await resetService.finish(
      email: widget.email,
      authToken: widget.authToken,
      password: password,
      createVault: (user) => vaultCubit.ensureRemoteCreated(user, password),
    );
    if (!mounted) return;
    setState(() => _working = false);
    switch (outcome) {
      case AccountResetOutcome.failed:
        setState(() => _error = str.accResetFailed);
        return;
      case AccountResetOutcome.resetWithoutVault:
      case AccountResetOutcome.success:
        l.i('Account reset completed: $outcome');
        // The user signs in with the new password in the normal way, which also opens the new Vault
        await accountCubit.forgetUser(vaultCubit.signout);
        if (!mounted) return;
        await accountCubit.startSignin(widget.email);
        if (!mounted) return;
        await DialogUtils.showSimpleAlertDialog(
          context,
          str.accResetVaultReset,
          outcome == AccountResetOutcome.success ? str.accResetFinished : str.accResetNeedsSubscription,
          routeAppend: 'accountResetFinished',
        );
        if (!mounted) return;
        await AppConfig.router.navigateTo(context, Routes.root, clearStack: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    final resetService = RepositoryProvider.of<AccountResetService>(context);
    final minutes = resetService.remainingMinutes(widget.authToken);
    // The server needs a few minutes in hand
    if (minutes <= 4) {
      return ColouredSafeArea(
        child: Scaffold(
          appBar: AppBar(title: Text(str.accResetLinkExpired)),
          body: Padding(padding: const EdgeInsets.all(16.0), child: Text(str.accResetLinkExpiredDetails)),
        ),
      );
    }
    return ColouredSafeArea(
      child: Scaffold(
        appBar: AppBar(title: Text(str.accResetVaultReset)),
        body: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(str.accResetTimeLimit(minutes - 2)),
                      Padding(padding: const EdgeInsets.only(top: 12.0), child: Text(str.accResetChooseNewPassword)),
                      Padding(
                        padding: const EdgeInsets.only(top: 16.0),
                        child: TextFormField(
                          controller: _password1,
                          obscureText: _obscured,
                          enableSuggestions: false,
                          autocorrect: false,
                          decoration: InputDecoration(
                            border: const OutlineInputBorder(),
                            labelText: str.newPassword,
                            suffixIcon: IconButton(
                              icon: Icon(_obscured ? Icons.visibility : Icons.visibility_off),
                              onPressed: () => setState(() => _obscured = !_obscured),
                            ),
                          ),
                          validator: (v) => (v?.isEmpty ?? true) ? str.this_field_required : null,
                        ),
                      ),
                      ValueListenableBuilder(
                        valueListenable: _password1,
                        builder: (context, TextEditingValue content, child) =>
                            PasswordStrengthWidget(testValue: content.text),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16.0),
                        child: TextFormField(
                          controller: _password2,
                          obscureText: _obscured,
                          enableSuggestions: false,
                          autocorrect: false,
                          decoration: InputDecoration(
                            border: const OutlineInputBorder(),
                            labelText: str.newPasswordRepeat,
                          ),
                          validator: (v) {
                            if (v?.isEmpty ?? true) return str.this_field_required;
                            return v != _password1.text ? str.setFilePassNotMatch : null;
                          },
                        ),
                      ),
                      CheckboxListTile(
                        value: _agreed,
                        title: Text(str.accResetIKnow, style: theme.textTheme.labelLarge),
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                        onChanged: (v) => setState(() => _agreed = v ?? false),
                      ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12.0),
                          child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                        ),
                      Align(
                        alignment: Alignment.center,
                        child: FilledButton(
                          onPressed: _working || !_agreed ? null : _reset,
                          child: _working
                              ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3))
                              : Text(str.accResetResetMyVault),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
