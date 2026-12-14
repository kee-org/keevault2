import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:keevault/config/platform.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/cubit/autofill_cubit.dart';
import 'package:keevault/cubit/interaction_cubit.dart';
import 'package:keevault/widgets/prc_dismiss_dialog.dart';
import 'package:keevault/widgets/prc_signup_prompt_dialog.dart';

import '../config/app.dart';
import '../config/routes.dart';
import '../cubit/account_cubit.dart';
import '../cubit/app_settings_cubit.dart';
import '../cubit/vault_cubit.dart';
import '../generated/l10n.dart';
import '../logging/logger.dart';
import 'layout/toast_width.dart';

enum InAppMessageTrigger { entryChanged, entryUnchanged, vaultSaved }

class InAppMessengerWidget extends InheritedWidget {
  const InAppMessengerWidget({
    super.key,
    required this.appSettingsState,
    required super.child,
    required this.navigatorKey,
  });

  final AppSettingsState appSettingsState;
  final GlobalKey<NavigatorState> navigatorKey;

  static InAppMessengerWidget of(BuildContext context) {
    final InAppMessengerWidget? result = context.dependOnInheritedWidgetOfExactType<InAppMessengerWidget>();
    assert(result != null, 'No InAppMessengerWidget found in context');
    return result!;
  }

  @override
  bool updateShouldNotify(InAppMessengerWidget oldWidget) => false;

  Future<void> showIfAppropriate(InAppMessageTrigger reason) async {
    final context = navigatorKey.currentState!.overlay!.context;
    final interactionCubit = BlocProvider.of<InteractionCubit>(context);
    final potentialMessagesPrioritised = [];
    if (reason == InAppMessageTrigger.entryChanged) {
      potentialMessagesPrioritised.add('iamMakeMoreChangesOrSave');
      potentialMessagesPrioritised.add('iamEmailSignup');
    } else if (reason == InAppMessageTrigger.entryUnchanged) {
      potentialMessagesPrioritised.add('iamAutofillDisabled');
    } else if (reason == InAppMessageTrigger.vaultSaved) {
      potentialMessagesPrioritised.add('iamSavingVault');
    }
    for (var iamName in potentialMessagesPrioritised) {
      if (iamName == 'iamAutofillDisabled' && !PlatformCapabilities.current.supportsOsAutofill) continue;
      final iam = (appSettingsState as AppSettingsBasic).iamFromName(iamName);

      final interactionState = (interactionCubit.state as InteractionBasic);
      final accountCubit = BlocProvider.of<AccountCubit>(context);
      final autofillState = BlocProvider.of<AutofillCubit>(context).state;
      if (!iam.isSuppressed(
        accountCubit,
        (autofillState is! AutofillAvailable || autofillState.enabled),
        interactionState,
      )) {
        ScaffoldMessenger.of(context)
          ..removeCurrentMaterialBanner()
          ..showMaterialBanner(_buildMaterialBanner(iamName, context));
        await BlocProvider.of<AppSettingsCubit>(context).iamDisplayed(iamName);
        // Only show one message per event to avoid overwhelming the user
        break;
      }
    }
  }

  MaterialBanner _buildMaterialBanner(String name, BuildContext context) {
    switch (name) {
      case 'iamEmailSignup':
        return _buildMaterialBannerEmailSignup(context);
      case 'iamMakeMoreChangesOrSave':
        return _buildMaterialBannerMakeMoreChangesOrSave(context);
      case 'iamAutofillDisabled':
        return _buildMaterialBannerAutofillDisabled(context);
      case 'iamSavingVault':
        return _buildMaterialBannerSavingVault(context);
    }
    throw Exception('Unknown banner type name $name');
  }

  MaterialBanner _buildMaterialBannerEmailSignup(BuildContext context) {
    final str = S.of(context);

    return _buildBanner(context, Text(str.bannerMsg1TitleB), <Widget>[
      TextButton(
        onPressed: () async {
          final appSettings = BlocProvider.of<AppSettingsCubit>(context);
          final sm = ScaffoldMessenger.of(context);
          final completed = await PRCSignupPromptDialog().show(context);
          if (completed ?? false) {
            await appSettings.iamEmailSignupSuppressUntil(DateTime(2122));
            sm.hideCurrentMaterialBanner();
          }
        },
        child: Text(str.alertYesPlease.toUpperCase()),
      ),
      TextButton(
        onPressed: () async {
          final appSettings = BlocProvider.of<AppSettingsCubit>(context);
          final sm = ScaffoldMessenger.of(context);
          final waitForDays = await BannerDismissDialog().show(context) ?? -1;
          l.d('Will wait for $waitForDays days until reshowing this message');
          await appSettings.iamEmailSignupSuppressUntil(
            waitForDays == -1 ? DateTime(2122) : DateTime.now().toUtc().add(Duration(days: waitForDays)),
          );
          sm.hideCurrentMaterialBanner();
        },
        child: Text(str.alertNo.toUpperCase()),
      ),
    ], null);
  }

  MaterialBanner _buildMaterialBannerMakeMoreChangesOrSave(BuildContext context) {
    final str = S.of(context);
    return _buildBanner(
      context,
      Column(
        children: [
          Padding(padding: const EdgeInsets.symmetric(vertical: 8.0), child: Text(str.makeMoreChangesOrSave1)),
          Padding(padding: const EdgeInsets.symmetric(vertical: 8.0), child: Text(str.makeMoreChangesOrSave2)),
          Padding(padding: const EdgeInsets.symmetric(vertical: 8.0), child: Text(str.makeMoreChangesOrSave3)),
        ],
      ),
      <Widget>[
        TextButton(
          onPressed: () async {
            final sm = ScaffoldMessenger.of(context);
            await BlocProvider.of<AppSettingsCubit>(context).iamMakeMoreChangesOrSaveSuppressUntil(DateTime(2122));
            sm.hideCurrentMaterialBanner();
          },
          child: Text(str.gotIt.toUpperCase()),
        ),
      ],
      null,
    );
  }

  MaterialBanner _buildBanner(BuildContext context, Widget content, List<Widget> actions, Widget? leading) =>
      buildInAppBanner(context, content: content, actions: actions, leading: leading);

  /// The message card is at most [maxToastWidth] wide, like the toasts. A MaterialBanner's margin is fixed when it is
  /// shown, so it could not follow the window when that is resized: the banner itself is transparent and the card is
  /// centred inside it instead.
  @visibleForTesting
  static MaterialBanner buildInAppBanner(
    BuildContext context, {
    required Widget content,
    required List<Widget> actions,
    Widget? leading,
  }) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final card = Material(
      elevation: 3,
      shadowColor: dark ? Colors.white : Colors.black,
      color: dark ? Colors.grey.shade900 : Colors.grey.shade300,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
            child: Row(
              children: [
                if (leading != null) Padding(padding: const EdgeInsetsDirectional.only(end: 16), child: leading),
                Expanded(child: content),
              ],
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: OverflowBar(spacing: 8, children: actions),
              ),
            ),
          ),
        ],
      ),
    );
    return MaterialBanner(
      padding: EdgeInsets.zero,
      margin: EdgeInsets.zero,
      elevation: 0,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      dividerColor: Colors.transparent,
      forceActionsBelow: true,
      minActionBarHeight: 0,
      content: Padding(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: maxToastWidth),
            child: card,
          ),
        ),
      ),
      // The actions are on the card. MaterialBanner needs at least one of its own.
      actions: const [SizedBox.shrink()],
    );
  }

  MaterialBanner _buildMaterialBannerAutofillDisabled(BuildContext context) {
    final str = S.of(context);
    return _buildBanner(context, Text(str.bannerMsgAutofillDisabled), <Widget>[
      TextButton(
        onPressed: () async {
          final sm = ScaffoldMessenger.of(context);
          if (KeeVaultPlatform.isAndroid) {
            await BlocProvider.of<AutofillCubit>(context).requestEnable();
            sm.hideCurrentMaterialBanner();
          } else if (KeeVaultPlatform.isIOS) {
            sm.hideCurrentMaterialBanner();
            if (BlocProvider.of<VaultCubit>(context).state is! VaultLoaded) return;
            await AppConfig.router.navigateTo(context, Routes.settings);
          }
        },
        child: Text(str.enableAutofill.toUpperCase()),
      ),
      TextButton(
        onPressed: () async {
          final sm = ScaffoldMessenger.of(context);
          final appSettings = BlocProvider.of<AppSettingsCubit>(context);
          final waitForDays = await BannerDismissDialog().show(context) ?? -1;
          l.d('Will wait for $waitForDays days until reshowing this message');
          await appSettings.iamAutofillDisabledSuppressUntil(
            waitForDays == -1 ? DateTime(2122) : DateTime.now().toUtc().add(Duration(days: waitForDays)),
          );
          sm.hideCurrentMaterialBanner();
        },
        child: Text(str.alertNo.toUpperCase()),
      ),
    ], null);
  }

  MaterialBanner _buildMaterialBannerSavingVault(BuildContext context) {
    final str = S.of(context);
    return _buildBanner(
      context,
      Column(
        children: [
          Padding(padding: const EdgeInsets.symmetric(vertical: 8.0), child: Text(str.bannerMsgSaving1)),
          Padding(padding: const EdgeInsets.symmetric(vertical: 8.0), child: Text(str.bannerMsgSaving2)),
        ],
      ),
      <Widget>[
        TextButton(
          onPressed: () async {
            final sm = ScaffoldMessenger.of(context);
            await BlocProvider.of<AppSettingsCubit>(context).iamSavingVaultSuppressUntil(DateTime(2122));
            sm.hideCurrentMaterialBanner();
          },
          child: Text(str.gotIt.toUpperCase()),
        ),
      ],
      Icon(Icons.lock),
    );
  }
}
