import 'dart:async';

import 'package:keevault/cubit/autofill_cubit.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/widgets/account_wrapper.dart';
import 'package:keevault/widgets/bottom.dart';

import '../cubit/account_cubit.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../cubit/vault_cubit.dart';
import 'coloured_safe_area_widget.dart';

class RootWidget extends StatefulWidget {
  const RootWidget({super.key});

  @override
  RootWidgetState createState() => RootWidgetState();
}

class RootWidgetState extends State<RootWidget> {
  @override
  void initState() {
    super.initState();
    unawaited(_updateStatus());
  }

  // Platform messages are asynchronous, so we initialize in an async method.
  Future<void> _updateStatus() async {
    setState(() {});
    await _startup();
  }

  // Cubit startup functions are idempotent
  Future<void> _startup() async {
    final accountCubit = BlocProvider.of<AccountCubit>(context);
    final vaultCubit = BlocProvider.of<VaultCubit>(context);
    await BlocProvider.of<AutofillCubit>(context).refresh(dialogHeaderText: S.of(context).autofillDialogHeader);
    await accountCubit.startup();
    final AccountState state = accountCubit.state;
    //TODO:f: need more exceptions like for email verification etc?
    if (state is AccountChosen && state is! AccountEmailChangeRequested) {
      await vaultCubit.startup(state.user, null);
    } else if (state is AccountLocalOnly) {
      await vaultCubit.startupFreeMode(null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lead = wideAppBarLeading(context);
    return ColouredSafeArea(
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: theme.scaffoldBackgroundColor,
          leading: lead.leading,
          leadingWidth: lead.leadingWidth,
          title: vaultLogo(context),
          centerTitle: true,
          toolbarHeight: vaultLogoToolbarHeight(context),
        ),
        body: Center(
          child: SingleChildScrollView(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: const <Widget>[AccountWrapperWidget()],
            ),
          ),
        ),
        bottomNavigationBar: mainBottomBar(context),
      ),
    );
  }
}
