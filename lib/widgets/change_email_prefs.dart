import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../account/account_management_launcher.dart';
import '../cubit/account_cubit.dart';
import '../generated/l10n.dart';
import 'centered_max_width.dart';
import 'coloured_safe_area_widget.dart';
import 'account_management_ui.dart';

class ChangeEmailPrefsWidget extends StatefulWidget {
  const ChangeEmailPrefsWidget({super.key});

  @override
  State<ChangeEmailPrefsWidget> createState() => _ChangeEmailPrefsWidgetState();
}

class _ChangeEmailPrefsWidgetState extends State<ChangeEmailPrefsWidget> {
  @override
  void initState() {
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);

    return BlocBuilder<AccountCubit, AccountState>(
      builder: (context, accountState) {
        List<Widget> children = [Text(str.settingsNotSignedInError)];
        if (accountState is AccountAuthenticated) {
          if (managesSubscriptionInPortal(accountState.user)) {
            children = [
              Padding(
                padding: const EdgeInsets.only(bottom: 16.0),
                child: Text(
                  'View and change your email preferences using the Kee Vault Account management site in your web browser.',
                ),
              ),
              Align(
                alignment: Alignment.center,
                child: TextButton.icon(
                  icon: Text(str.manageAccount),
                  label: Icon(Icons.open_in_new),
                  onPressed: () async => await AccountManagementUi.open(
                    context,
                    accountState.user,
                    AccountManagementDestination.manageAccount,
                  ),
                ),
              ),
            ];
          } else {
            children = [
              Padding(
                padding: const EdgeInsets.only(bottom: 16.0),
                child: Text(
                  'Unsubscribe from any emails you do not want to receive more of when the next email arrives. We do not yet support the viewing of current email preferences or the ability to resubscribe to our marketing emails.',
                ),
              ),
            ];
          }
        }

        return ColouredSafeArea(
          child: Scaffold(
            key: widget.key,
            appBar: AppBar(title: centeredAppBarTitle(context, str.changeEmailPrefs)),
            body: SingleChildScrollView(
              child: CenteredMaxWidth(
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: SafeArea(
                    top: false,
                    left: false,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
