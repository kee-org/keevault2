import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:keevault/config/app.dart';
import 'package:keevault/config/routes.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/autofill_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/vault_backend/user.dart';

import '../config/platform_capabilities.dart';
import '../cubit/interaction_cubit.dart';
import '../generated/l10n.dart';
import 'notched_bottom_app_bar.dart';
import 'dialog_utils.dart';
import 'in_app_messenger.dart';
import 'layout/layout_class.dart';
import 'kee/kee_status_icon.dart';
import 'layout/side_sheet.dart';
import 'vault_drawer.dart';

/// The main menu: the contents of the bottom sheet on phones and of the side drawer of the wide layouts
class BottomDrawerWidget extends StatelessWidget {
  const BottomDrawerWidget({super.key, this.showVaultActions = true, this.showLogo = true, this.fillHeight = false});

  /// Whether the menu fills the height it is given (the side sheet), keeping the Kee status at the very bottom of it,
  /// rather than being only as tall as its items (the bottom sheet)
  final bool fillHeight;

  /// Whether to head the menu with the logo (the side sheet has a title instead)
  final bool showLogo;

  /// Whether the vault status row offers Save and Lock buttons too (the wide layout has those in its toolbar)
  final bool showVaultActions;

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return BlocBuilder<AccountCubit, AccountState>(
      builder: (context, accountState) {
        User? user = (accountState is AccountChosen) ? accountState.user : null;
        final emailAddress = user?.email ?? str.notSignedIn;
        return BlocBuilder<VaultCubit, VaultState>(
          builder: (context, state) {
            return BlocBuilder<AutofillCubit, AutofillState>(
              builder: (context, autoFillState) {
                final items = <Widget>[
                  if (showLogo) ...[
                    Image(image: AssetImage('assets/vault.png'), excludeFromSemantics: true, height: 32),
                    Divider(),
                  ],
                  if (state is VaultLoaded && !autofillSimpleUIMode(autoFillState))
                    VaultDrawerWidget(showActions: showVaultActions),
                  if (state is VaultLoaded && !autofillSimpleUIMode(autoFillState)) Divider(),
                  AccountDrawerWidget(emailAddress: emailAddress, user: user, str: str),
                  Divider(),
                  // Maybe small chance of context being lost in between navigator pop and next navigation request?
                  // Hasn't happened yet and may not be possible but if mysterious WTF errors are thrown on navigation
                  // on some devices, could look there as a starting point.
                  if (state is VaultLoaded && !autofillSimpleUIMode(autoFillState))
                    ListTile(
                      leading: Icon(Icons.flash_on),
                      title: Text(str.generateSinglePassword),
                      onTap: () async {
                        Navigator.pop(context);
                        await AppConfig.router.navigateTo(context, Routes.passwordGenerator);
                      },
                    ),
                  if (state is VaultLoaded && !autofillSimpleUIMode(autoFillState))
                    ListTile(
                      leading: Icon(Icons.swap_horiz),
                      title: Text(str.importExport),
                      onTap: () async {
                        Navigator.pop(context);
                        await AppConfig.router.navigateTo(context, Routes.importExport);
                      },
                    ),
                  if (state is VaultLoaded && !autofillSimpleUIMode(autoFillState))
                    ListTile(
                      leading: Icon(Icons.settings),
                      title: Text(str.settings),
                      onTap: () async {
                        Navigator.pop(context);
                        await AppConfig.router.navigateTo(context, Routes.settings);
                      },
                    ),
                  ListTile(
                    leading: Icon(Icons.help),
                    title: Text(str.help),
                    onTap: () async {
                      Navigator.pop(context);
                      await AppConfig.router.navigateTo(context, Routes.help);
                    },
                  ),
                ];
                final list = ListView(shrinkWrap: true, padding: EdgeInsets.all(8), children: items);
                // Last, at the very bottom of the menu, outside the scrolling list
                final capabilities = PlatformCapabilities.current;
                // Phones can never host the Kee extension connection, so they get no item and no space for it
                final keeItem = (capabilities.supportsKeeEventBridge || capabilities.supportsKeeWebSocketServer)
                    ? const Padding(padding: EdgeInsets.fromLTRB(8, 0, 8, 8), child: KeeStatusMenuItem())
                    : const SizedBox.shrink();
                return Column(
                  mainAxisSize: fillHeight ? MainAxisSize.max : MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    fillHeight ? Expanded(child: list) : Flexible(child: list),
                    keeItem,
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}

bool autofillSimpleUIMode(AutofillState autoFillState) {
  return autoFillState is AutofillSaving || autoFillState is AutofillRequested;
}

class AccountDrawerWidget extends StatelessWidget {
  const AccountDrawerWidget({super.key, required this.emailAddress, required this.user, required this.str});

  final String emailAddress;
  final User? user;
  final S str;

  Future<void> _forgetUser(BuildContext context) async {
    await BlocProvider.of<AccountCubit>(context).forgetUser(BlocProvider.of<VaultCubit>(context).signout);
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<VaultCubit, VaultState>(
      builder: (context, state) {
        return BlocBuilder<AutofillCubit, AutofillState>(
          builder: (context, autoFillState) {
            final registrationEnabled = PlatformCapabilities.current.registrationEnabled;
            final theme = Theme.of(context);
            final headerColor = theme.brightness == Brightness.light
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurface;
            final accountActionSection = (user?.email != null)
                ? ExpansionTile(
                    initiallyExpanded: state is! VaultLoaded,
                    leading: Icon(Icons.person),
                    title: Text(emailAddress),
                    textColor: headerColor,
                    iconColor: headerColor,
                    children: [
                      OverflowBar(
                        alignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          OutlinedButton(
                            onPressed: () async {
                              Navigator.pop(context);
                              await _forgetUser(context);
                            },
                            child: Text(str.signout.toUpperCase()),
                          ),
                        ],
                      ),
                    ],
                  )
                : Card(
                    clipBehavior: Clip.antiAlias,
                    elevation: 1,
                    child: Column(
                      children: [
                        ListTile(
                          title: Text(
                            'Use your Vault on multiple devices with a Kee Vault account',
                            textAlign: TextAlign.center,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 20),
                          child: OverflowBar(
                            alignment: MainAxisAlignment.center,
                            children: [
                              FilledButton(
                                onPressed: () async {
                                  Navigator.pop(context);
                                  await _forgetUser(context);
                                },
                                child: Text('Sign in ${registrationEnabled ? 'or Register' : ''}'.toUpperCase()),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
            return Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: (!autofillSimpleUIMode(autoFillState))
                  ? accountActionSection
                  : ListTile(leading: Icon(Icons.person), title: Text(emailAddress)),
            );
          },
        );
      },
    );
  }
}

/// The notch of a bottom bar with a docked floating action button. The notch is cut to the button's actual bounds (the
/// Scaffold passes them in), so it fits a round button and an extended one (a lozenge of any label width) alike.
const fabNotchShape = AutomaticNotchedShape(RoundedRectangleBorder(), StadiumBorder());

/// Gap between the bar's content and the notch, and the notch margin
const _fabNotchMargin = 4.0;

/// Room a docked extended floating action button with [label] takes at the end of the bar, including its margin from
/// the edge of the screen, its own padding and the notch. Measured with the current text scale and label style, so a
/// long label in another language or a large text scale gets the room it needs.
double _extendedFabReserveWidth(BuildContext context, String label) {
  final theme = Theme.of(context);
  final labelStyle =
      theme.floatingActionButtonTheme.extendedTextStyle ??
      theme.textTheme.labelLarge?.copyWith(letterSpacing: 1.2) ??
      const TextStyle();
  final painter = TextPainter(
    text: TextSpan(text: label, style: labelStyle),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  // Icon (24) with its spacing (8), padding (16 at the start, 20 at the end), and the default minimum width (80)
  final fabWidth = math.max(80.0, painter.width + 24 + 8 + 16 + 20);
  painter.dispose();
  const screenMargin = 16.0;
  return fabWidth + screenMargin + _fabNotchMargin;
}

/// The row inside a [BottomAppBar]: the [leading] buttons, then the [centre] button taking the room that is left, then the
/// room a docked extended floating action button labelled [fabLabel] needs, so that nothing is drawn under it.
class BottomBarContent extends StatelessWidget {
  const BottomBarContent({required this.leading, required this.centre, this.fabLabel, super.key});

  final List<Widget> leading;
  final Widget centre;
  final String? fabLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      // We have to wrap in a Container with transparent color because otherwise taps bubble
      // up to the underlying Stack and entry list items contained within.
      color: Colors.transparent,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final label = fabLabel;
          // The leading buttons take 136dp at most; the rest of the width is what the centre button has to share
          final fabReserve = label == null
              ? 0.0
              : math.min(_extendedFabReserveWidth(context, label), math.max(0.0, constraints.maxWidth - 136.0));
          return Row(
            children: [
              ...leading,
              // Shrinks the centre button to fit the room left between the leading buttons and the floating action button
              Expanded(
                child: FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: centre),
              ),
              SizedBox(width: fabReserve),
            ],
          );
        },
      ),
    );
  }
}

class BottomBarWidget extends StatelessWidget {
  final void Function() _toggleBottomDrawerVisibility;
  final Widget? centreButton;

  /// The label of an extended floating action button docked at the end of this bar, if there is one. The bar keeps its
  /// content clear of that button, so pass null when no such button is shown.
  final String? fabLabel;

  const BottomBarWidget(this._toggleBottomDrawerVisibility, {this.centreButton, this.fabLabel, super.key});

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return BlocBuilder<EntryCubit, EntryState>(
      builder: (context, state) {
        final vaultCubit = BlocProvider.of<VaultCubit>(context);
        final vaultState = vaultCubit.state;
        VaultLoaded loadedVaultState;
        if (vaultState is VaultLoaded) {
          loadedVaultState = vaultState;
        } else {
          return BottomAppBar(
            //elevation: 11,
            height: 48,
            child: Container(
              // We have to wrap in a Container with transparent color because otherwise taps bubble
              // up to the underlying Stack and entry list items contained within.
              color: Colors.transparent,
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(Icons.menu),
                    onPressed: _toggleBottomDrawerVisibility,
                    visualDensity: VisualDensity.compact,
                  ),
                  Spacer(),
                ],
              ),
            ),
          );
        }
        final loadedState = state is EntryLoaded ? state : null;
        final bool entryEditing = loadedState != null ? true : false;
        const sipi = SaveInProgressIndicatorWidget();

        return NotchedBottomAppBar(
          shape: fabNotchShape,
          notchMargin: _fabNotchMargin,
          //elevation: 11,
          child: BottomBarContent(
            fabLabel: fabLabel,
            leading: [
              IconButton(
                icon: Icon(Icons.menu),
                onPressed: _toggleBottomDrawerVisibility,
                visualDensity: VisualDensity.compact,
              ),
              VaultStatusIconWidget(),
              if (loadedVaultState is VaultSaving || loadedVaultState is VaultUpdatingLocalFromAutofill) sipi,
              if (loadedVaultState is! VaultSaving && loadedVaultState is! VaultUpdatingLocalFromAutofill)
                SizedBox(width: 40, height: 40),
            ],
            centre:
                centreButton ??
                SaveButtonWidget(
                  title: str.saveVault.toUpperCase(),
                  visible:
                      (!vaultCubit.isAutofilling() &&
                      !entryEditing &&
                      loadedVaultState.vault.files.current.isDirty &&
                      loadedVaultState is! VaultSaving &&
                      loadedVaultState is! VaultUpdatingLocalFromRemote &&
                      loadedVaultState is! VaultUpdatingLocalFromAutofill),
                ),
          ),
        );
      },
    );
  }
}

class VaultStatusIconWidget extends StatelessWidget {
  const VaultStatusIconWidget({super.key});

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return BlocBuilder<VaultCubit, VaultState>(
      builder: (context, state) {
        final icon = _buildIcon(state, str);
        return icon != null
            ? IconButton(
                icon: icon,
                onPressed: () async {
                  await DialogUtils.showSimpleAlertDialog(
                    context,
                    _buildTitle(state, str).data,
                    _buildDescription(state, str),
                    routeAppend: 'vaultStatusExplanation',
                  );
                },
              )
            : SizedBox();
      },
    );
  }

  Icon? _buildIcon(VaultState state, S str) {
    if (state is VaultUploadCredentialsRequired) {
      return Icon(Icons.error);
    } else if (state is VaultSaving) {
      return null;
    } else if (state is VaultRefreshing) {
      return null;
    } else if (state is VaultBackgroundError) {
      return Icon(Icons.sync_problem);
    } else if (state is VaultLoaded) {
      if (state.vault.hasPendingChanges) {
        return Icon(Icons.sync_lock);
      }
      return null;
    }
    // States without a status to show (locked, credentials required, etc.) show nothing rather than a placeholder
    return null;
  }

  Text _buildTitle(VaultState state, S str) {
    if (state is VaultUploadCredentialsRequired) {
      return Text(str.vaultStatusActionNeeded);
    } else if (state is VaultSaving && state.remotely) {
      return Text(str.vaultStatusUploading);
    } else if (state is VaultSaving && state.locally) {
      return Text(str.vaultStatusSaving);
    } else if (state is VaultRefreshing) {
      return Text(str.vaultStatusRefreshing);
    } else if (state is VaultBackgroundError) {
      return Text(str.vaultStatusError);
    } else if (state is VaultLoaded) {
      if (state.vault.hasPendingChanges) {
        return Text(str.vaultStatusSaveNeeded);
      }
      return Text(str.vaultStatusLoaded);
    }
    return Text(str.vaultStatusUnknownState);
  }

  String _buildDescription(VaultState state, S str) {
    if (state is VaultUploadCredentialsRequired) {
      return str.vaultStatusDescPasswordChanged;
    } else if (state is VaultBackgroundError) {
      return state.message;
    } else if (state is VaultLoaded) {
      if (state.vault.hasPendingChanges) {
        return str.vaultStatusDescSaveNeeded;
      }
      return str.vaultStatusDescLoaded;
    }
    return str.vaultStatusDescUnknown;
  }
}

class SaveButtonWidget extends StatefulWidget {
  final String title;
  final bool visible;

  const SaveButtonWidget({super.key, required this.title, required this.visible});

  @override
  State<SaveButtonWidget> createState() => _SaveButtonWidgetState();
}

class _SaveButtonWidgetState extends State<SaveButtonWidget> {
  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: widget.visible ? 1.0 : 0.0,
      duration: Duration(milliseconds: 300),
      child: FilledButton(
        onPressed: () async {
          if (!widget.visible) return;
          final iam = InAppMessengerWidget.of(context);
          final vaultCubit = BlocProvider.of<VaultCubit>(context);
          final accCubit = BlocProvider.of<AccountCubit>(context);
          await BlocProvider.of<InteractionCubit>(context).databaseSaved();
          await iam.showIfAppropriate(InAppMessageTrigger.vaultSaved);
          await vaultCubit.save(accCubit.currentUserIfKnown);
        },
        child: Text(widget.title),
      ),
    );
  }
}

class SaveInProgressIndicatorWidget extends StatefulWidget {
  const SaveInProgressIndicatorWidget({super.key});

  @override
  State<SaveInProgressIndicatorWidget> createState() => _SaveInProgressIndicatorWidgetState();
}

class _SaveInProgressIndicatorWidgetState extends State<SaveInProgressIndicatorWidget> with TickerProviderStateMixin {
  final Tween<double> _tween = Tween(begin: 0.66, end: 1);

  late final AnimationController _controller = AnimationController(
    duration: const Duration(milliseconds: 1000),
    vsync: this,
  )..repeat(reverse: true);
  late final Animation<double> _animation = CurvedAnimation(parent: _controller, curve: Curves.ease);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return Tooltip(
      message: str.saveExplainerAlertTitle,
      child: ScaleTransition(
        scale: _tween.animate(_animation),
        child: const Padding(padding: EdgeInsets.all(8.0), child: Icon(Icons.lock)),
      ),
    );
  }
}

/// The leading edge of the app bar of full screen pages. In the wide layouts a page that can be gone back from (the
/// screens the main menu opens, for example) has the back button and nothing else, and a page that cannot (the unlock
/// page) has the hamburger button that opens the main menu. Otherwise nothing, so that the app bar does what it always did
/// and the page has the menu button in its bottom bar ([mainBottomBar]).
({Widget? leading, double? leadingWidth}) wideAppBarLeading(BuildContext context) {
  if (!useWideChrome(context)) return (leading: null, leadingWidth: null);
  // This page's own position in the stack, not whether anything (such as the menu sheet that is open over it) is above it
  final canGoBack = ModalRoute.of(context)?.canPop ?? false;
  // The default leading widget of an app bar is the back button, so leave that to it
  if (canGoBack) return (leading: null, leadingWidth: null);
  return (
    // Pinned to the top of the app bar, which is taller than usual where it holds the large logo, so that the button is
    // in the same place on every page
    leading: Align(
      alignment: AlignmentDirectional.topStart,
      child: SizedBox(
        height: kToolbarHeight,
        child: IconButton(
          icon: const Icon(Icons.menu),
          tooltip: S.of(context).mainMenu,
          onPressed: () => toggleBottomDrawerVisibility(context),
        ),
      ),
    ),
    leadingWidth: 64,
  );
}

/// The vault logo that heads the sign-in, unlock and similar pages. Bigger when there is room for it.
Widget vaultLogo(BuildContext context) => Image(
  image: const AssetImage('assets/vault.png'),
  excludeFromSemantics: true,
  height: useWideChrome(context) ? 96 : 48,
);

/// Height of the app bar that holds [vaultLogo]
double vaultLogoToolbarHeight(BuildContext context) => useWideChrome(context) ? 144 : 80;

/// The bottom bar of full screen pages, which is where the phone layouts have the menu button. The wide layouts have it
/// at the top instead ([wideMainMenuButton]).
Widget? mainBottomBar(BuildContext context) =>
    useWideChrome(context) ? null : BottomBarWidget(() => toggleBottomDrawerVisibility(context));

/// Opens the main menu: a side sheet in the wide layouts, otherwise a bottom sheet. The wide vault screen has Save and
/// Lock in its toolbar, so it asks for them to be left out of the menu's vault status row ([showVaultActions]).
void toggleBottomDrawerVisibility(BuildContext context, {bool showVaultActions = true}) {
  _removeKeyboardFocus(context);
  if (useWideChrome(context)) {
    unawaited(
      showSideSheet(
        context,
        title: S.of(context).mainMenu,
        builder: (context) => BottomDrawerWidget(showVaultActions: showVaultActions, showLogo: false, fillHeight: true),
      ),
    );
    return;
  }
  unawaited(
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.only(topLeft: Radius.circular(10.0), topRight: Radius.circular(10.0)),
      ),
      builder: (BuildContext context) {
        return BottomDrawerWidget();
      },
    ),
  );
}

void _removeKeyboardFocus(BuildContext context) {
  FocusScope.of(context).unfocus();
}
