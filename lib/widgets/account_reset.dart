import 'package:email_validator/email_validator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../account/account_reset_service.dart';
import '../generated/l10n.dart';
import '../logging/logger.dart';
import 'coloured_safe_area_widget.dart';
import 'dialog_utils.dart';

/// First step of an account reset: the email address of the account. The server emails a link to it.
class AccountResetWidget extends StatefulWidget {
  const AccountResetWidget({super.key, this.emailAddress});

  final String? emailAddress;

  @override
  State<AccountResetWidget> createState() => _AccountResetWidgetState();
}

class _AccountResetWidgetState extends State<AccountResetWidget> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _email;
  bool _agreed = false;
  bool _sending = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _email = TextEditingController(text: widget.emailAddress ?? '');
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!(_formKey.currentState?.validate() ?? false) || !_agreed) return;
    final str = S.of(context);
    final resetService = RepositoryProvider.of<AccountResetService>(context);
    setState(() {
      _sending = true;
      _failed = false;
    });
    final email = _email.text.trim().toLowerCase();
    final started = await resetService.start(email);
    if (!mounted) return;
    setState(() {
      _sending = false;
      _failed = !started;
    });
    if (started) {
      l.d('Account reset email requested');
      await DialogUtils.showSimpleAlertDialog(
        context,
        str.accResetStarted,
        str.accResetCheckEmails,
        routeAppend: 'accountResetStarted',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    return ColouredSafeArea(
      child: Scaffold(
        appBar: AppBar(title: Text(str.accResetForgotPassword)),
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
                      Text(str.accResetOhNo, style: theme.textTheme.headlineSmall),
                      for (final paragraph in [
                        str.accResetDesc1,
                        str.accResetDesc2,
                        str.accResetDesc3,
                        str.accResetDesc5,
                      ])
                        Padding(padding: const EdgeInsets.only(top: 12.0), child: Text(paragraph)),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16.0),
                        child: TextFormField(
                          controller: _email,
                          decoration: InputDecoration(border: const OutlineInputBorder(), labelText: str.email),
                          autocorrect: false,
                          enableSuggestions: false,
                          keyboardType: TextInputType.emailAddress,
                          validator: (v) => !EmailValidator.validate(v?.trim() ?? '') ? str.emailValidationFail : null,
                        ),
                      ),
                      Text(str.accResetDesc6),
                      CheckboxListTile(
                        value: _agreed,
                        title: Text(str.accResetIUnderstand, style: theme.textTheme.labelLarge),
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                        onChanged: (v) => setState(() => _agreed = v ?? false),
                      ),
                      if (_failed)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12.0),
                          child: Text(str.accResetFailed, style: TextStyle(color: theme.colorScheme.error)),
                        ),
                      Align(
                        alignment: Alignment.center,
                        child: FilledButton(
                          onPressed: _sending || !_agreed ? null : _send,
                          child: _sending
                              ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3))
                              : Text(str.accResetSendEmail),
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
