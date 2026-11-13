import 'package:flutter/gestures.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:keevault/config/platform.dart';

import '../cubit/app_settings_cubit.dart';
import '../generated/l10n.dart';
import 'centered_max_width.dart';
import 'free_user_dialog.dart';
import 'password_strength.dart';

typedef SubmitCallback = Future<void> Function(String string);

class VaultLocalOnlyCreateWidget extends StatefulWidget {
  const VaultLocalOnlyCreateWidget({
    super.key,
    required this.onSubmit,
    required this.onCancel,
    required this.showError,
  });

  final bool showError;
  final SubmitCallback onSubmit;
  final void Function() onCancel;

  @override
  State<VaultLocalOnlyCreateWidget> createState() => _VaultLocalOnlyCreateWidgetState();
}

class _VaultLocalOnlyCreateWidgetState extends State<VaultLocalOnlyCreateWidget> {
  final _formKey = GlobalKey<FormState>();
  String? submittedValue;
  bool _userAgreed = false;
  // Web only: the vault lives in the browser's storage, which the browser can delete (spec 8.4)
  bool _webRiskAcknowledged = false;
  final TextEditingController _password = TextEditingController();
  final TextEditingController _confirmPassword = TextEditingController();
  bool password1Obscured = true;
  bool password2Obscured = true;

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    final mainColor = theme.brightness == Brightness.dark ? theme.colorScheme.secondary : theme.colorScheme.primary;
    return CenteredMaxWidth(
      child: Form(
        key: _formKey,
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 16.0),
                child: Text(str.chooseAPassword, style: theme.textTheme.titleLarge),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 16.0),
                child: Text(
                  KeeVaultPlatform.isWeb
                      ? str.localOnlyIntroWeb
                      : KeeVaultPlatform.isDesktop
                      ? str.localOnlyIntroDesktop
                      : str.localOnlyIntro,
                ),
              ),
              if (KeeVaultPlatform.isWeb) _buildWebStorageWarning(context),
              Padding(padding: const EdgeInsets.only(bottom: 16.0), child: Text(str.registrationBlurb1)),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8.0),
                child: TextFormField(
                  controller: _password,
                  obscureText: password1Obscured,
                  enableSuggestions: false,
                  autofillHints: KeeVaultPlatform.isIOS ? [AutofillHints.oneTimeCode] : null,
                  spellCheckConfiguration: SpellCheckConfiguration.disabled(),
                  autocorrect: false,
                  decoration: InputDecoration(
                    border: OutlineInputBorder(),
                    labelText: str.newPassword,
                    errorText: null,
                    suffixIcon: IconButton(
                      icon: Icon(password1Obscured ? Icons.visibility : Icons.visibility_off),
                      onPressed: () {
                        setState(() {
                          password1Obscured = !password1Obscured;
                        });
                      },
                    ),
                  ),
                  validator: (value) {
                    if (value?.isEmpty ?? false) {
                      return str.this_field_required;
                    }
                    return null;
                  },
                  onSaved: (String? value) {
                    submittedValue = value;
                  },
                  keyboardType: TextInputType.visiblePassword,
                ),
              ),
              ValueListenableBuilder(
                valueListenable: _password,
                builder: (context, TextEditingValue content, child) {
                  return PasswordStrengthWidget(testValue: content.text);
                },
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8.0),
                child: TextFormField(
                  controller: _confirmPassword,
                  obscureText: password2Obscured,
                  autofillHints: KeeVaultPlatform.isIOS ? [AutofillHints.oneTimeCode] : null,
                  spellCheckConfiguration: SpellCheckConfiguration.disabled(),
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: InputDecoration(
                    border: OutlineInputBorder(),
                    labelText: str.newPasswordRepeat,
                    errorText: widget.showError ? str.setFilePassNotMatch : null,
                    suffixIcon: IconButton(
                      icon: Icon(password2Obscured ? Icons.visibility : Icons.visibility_off),
                      onPressed: () {
                        setState(() {
                          password2Obscured = !password2Obscured;
                        });
                      },
                    ),
                  ),
                  validator: (value) {
                    if (value?.isEmpty ?? false) {
                      return str.this_field_required;
                    }
                    if (value != _password.text) {
                      return str.setFilePassNotMatch;
                    }
                    return null;
                  },
                  onSaved: (String? value) {
                    submittedValue = value;
                  },
                  keyboardType: TextInputType.visiblePassword,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8.0),
                child: RichText(
                  text: TextSpan(
                    style: theme.textTheme.bodyMedium,
                    children: <TextSpan>[
                      TextSpan(text: str.localOnlyAgree1),
                      TextSpan(
                        text: str.localOnlyAgree2,
                        style: theme.textTheme.bodyMedium!.copyWith(color: mainColor, fontWeight: FontWeight.bold),
                        recognizer: TapGestureRecognizer()
                          ..onTap = () async {
                            await FreeUserTermsDialog().show(context);
                          },
                      ),
                      TextSpan(
                        text: KeeVaultPlatform.isWeb
                            ? str.localOnlyAgree3Web
                            : KeeVaultPlatform.isDesktop
                            ? str.localOnlyAgree3Desktop
                            : str.localOnlyAgree3,
                      ),
                    ],
                  ),
                ),
              ),
              CheckboxListTile(
                value: _userAgreed,
                title: Text(str.localOnlyAgree4),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                onChanged: (bool? value) {
                  setState(() {
                    _userAgreed = value!;
                  });
                },
              ),
              FilledButton(
                onPressed: _userAgreed && (!KeeVaultPlatform.isWeb || _webRiskAcknowledged)
                    ? () async {
                        if (_formKey.currentState!.validate()) {
                          _formKey.currentState!.save();
                          await widget.onSubmit(submittedValue!);
                        }
                      }
                    : null,
                child: Text(str.createVault),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 8.0),
                child: TextButton(onPressed: widget.onCancel, child: Text(str.back)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWebStorageWarning(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    final persistent = (BlocProvider.of<AppSettingsCubit>(context).state as AppSettingsBasic).webStoragePersistent;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: theme.colorScheme.error),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(str.webFreeVaultWarningTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              for (final line in [
                str.webFreeVaultWarning1,
                str.webFreeVaultWarning2,
                str.webFreeVaultWarning3,
                str.webFreeVaultWarning4,
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 4.0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('\u2022 '),
                      Expanded(child: Text(line)),
                    ],
                  ),
                ),
              if (persistent == false)
                Padding(
                  padding: const EdgeInsets.only(top: 4.0),
                  child: Text(
                    str.webFreeVaultPersistenceDenied,
                    style: theme.textTheme.bodyMedium!.copyWith(
                      color: theme.colorScheme.error,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                )
              else if (persistent == true)
                Padding(padding: const EdgeInsets.only(top: 4.0), child: Text(str.webFreeVaultPersistenceGranted)),
              CheckboxListTile(
                value: _webRiskAcknowledged,
                title: Text(str.webFreeVaultAck),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                onChanged: (bool? value) {
                  setState(() {
                    _webRiskAcknowledged = value ?? false;
                  });
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
