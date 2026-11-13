import 'package:email_validator/email_validator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:keevault/config/platform_capabilities.dart';

import '../generated/l10n.dart';
import 'centered_max_width.dart';

typedef SubmitCallback = Future<void> Function(String string);

class VaultAccountCredentialsWidget extends StatefulWidget {
  const VaultAccountCredentialsWidget({
    super.key,
    required this.onSignInRequest,
    required this.onLocalOnlyRequested,
    required this.onRegisterRequest,
    this.preferSignIn = false,
    this.onResetRequest,
  });

  final SubmitCallback onSignInRequest;
  final void Function() onLocalOnlyRequested;
  final SubmitCallback onRegisterRequest;

  /// Start on the "Existing user" tab
  final bool preferSignIn;

  /// Shows a "Forgot password" button on the "Existing user" tab. Receives the email typed in the field (trimmed and
  /// lower-cased) when it is a valid address, otherwise null.
  final void Function(String? email)? onResetRequest;

  @override
  State<VaultAccountCredentialsWidget> createState() => _VaultAccountCredentialsWidgetState();
}

class _VaultAccountCredentialsWidgetState extends State<VaultAccountCredentialsWidget>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  String? submittedValue;
  final registrationEnabled = PlatformCapabilities.current.registrationEnabled;
  late bool newUser = registrationEnabled && !widget.preferSignIn;

  late TabController _tabController;
  final _emailController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(vsync: this, length: 2, initialIndex: newUser ? 0 : 1);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging) {
        if (_tabController.index == 0) {
          setState(() {
            newUser = true;
          });
        } else {
          setState(() {
            newUser = false;
          });
        }
      }
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  void _onResetButton() {
    final email = _emailController.text.trim().toLowerCase();
    widget.onResetRequest!(EmailValidator.validate(email) ? email : null);
  }

  Future<void> onSubmitButton() async {
    if (_formKey.currentState!.validate()) {
      _formKey.currentState!.save();
      await registerOrSignin(submittedValue!);
    }
  }

  Future<void> registerOrSignin(String value) async {
    if (newUser) {
      await widget.onRegisterRequest(value);
    } else {
      await widget.onSignInRequest(value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    final mainColor = theme.brightness == Brightness.dark ? theme.colorScheme.secondary : theme.colorScheme.primary;
    return CenteredMaxWidth(
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
                child: Text(str.welcomeToKeeVault, style: theme.textTheme.headlineSmall),
              ),
            ),
            Align(
              alignment: Alignment.center,
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.all(Radius.circular(5)),
                    border: Border.all(color: theme.colorScheme.primary, width: 2),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: Text(
                          'Sign in ${registrationEnabled ? 'or Register for' : 'to'} your Kee Vault account',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleLarge?.copyWith(height: 1.2, color: mainColor),
                        ),
                      ),
                      if (registrationEnabled)
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Theme(
                              data: theme.copyWith(
                                tabBarTheme: theme.tabBarTheme.copyWith(
                                  labelColor: mainColor,
                                  indicatorColor: mainColor,
                                  indicatorSize: TabBarIndicatorSize.tab,
                                  dividerHeight: 0,
                                  tabAlignment: TabAlignment.center,
                                ),
                              ),
                              child: Container(
                                padding: EdgeInsets.zero,
                                margin: EdgeInsets.zero,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    TabBar(
                                      padding: EdgeInsets.only(left: 16, right: 16, bottom: 4),
                                      controller: _tabController,
                                      tabs: <Widget>[
                                        Tab(icon: Icon(Icons.person_add_alt_1), text: str.newUser),
                                        Tab(icon: Icon(Icons.person), text: str.existingUser),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
                        child: TextFormField(
                          controller: _emailController,
                          decoration: InputDecoration(
                            border: const OutlineInputBorder(),
                            hintText: str.enter_your_email_address,
                            labelText: str.email,
                          ),
                          validator: (value) {
                            if (value?.isEmpty ?? false) {
                              return str.this_field_required;
                            }
                            return !EmailValidator.validate(value ?? '') ? str.emailValidationFail : null;
                          },
                          onSaved: (String? value) {
                            submittedValue = value?.trim().toLowerCase();
                          },
                          onFieldSubmitted: (value) async {
                            if (_formKey.currentState!.validate()) {
                              await registerOrSignin(value);
                            }
                          },
                          autofillHints: [AutofillHints.email],
                          spellCheckConfiguration: SpellCheckConfiguration.disabled(),
                          autofocus: false,
                          autocorrect: false,
                          enableSuggestions: false,
                          textCapitalization: TextCapitalization.none,
                          keyboardType: TextInputType.emailAddress,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12.0, 4.0, 12.0, 12.0),
                        child: FilledButton(
                          onPressed: onSubmitButton,
                          child: Text(newUser == true ? str.register : str.signin),
                        ),
                      ),
                      if (!newUser && widget.onResetRequest != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12.0, 0, 12.0, 4.0),
                          child: TextButton(onPressed: _onResetButton, child: Text(str.accResetForgotPassword)),
                        ),
                      Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: Text(
                          'Privacy note: Your email address does not leave your device when you press "${newUser ? str.register : str.signin}"',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium?.copyWith(
                            height: 1.4,
                            fontSize: (theme.textTheme.titleMedium!.fontSize ?? 14) - 3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Text(
                'Alternatively, you can use the app for free on this device',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  height: 1.4,
                  fontSize: (theme.textTheme.titleMedium!.fontSize ?? 14) - 2,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 50.0),
              child: FilledButton(onPressed: widget.onLocalOnlyRequested, child: const Text('Use for free')),
            ),
          ],
        ),
      ),
    );
  }
}
