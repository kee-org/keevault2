import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../cubit/kv1_welcome_cubit.dart';
import '../cubit/vault_cubit.dart';
import '../generated/l10n.dart';
import 'layout/layout_class.dart';

/// The first-run introduction to the vault screen (`introShownVaultSummary`) waits while this is true, so that a returning
/// Kee Vault 1 user sees the welcome (a dialog, see [Kv1WelcomeListener]) first and the introduction straight after it,
/// rather than the two on top of each other. [Kv1WelcomeCubit] only ever has the welcome pending for such a user, and
/// only until the dialog has been dismissed once.
bool kv1WelcomeBlocksIntro(Kv1WelcomeState state) => state.unlockPending;

/// Shown to a returning Kee Vault 1 user on the sign-in screen and on the screen that asks for their password: the same
/// account and password work, and the browser extension too. Dismissed once, and not shown again.
class Kv1WelcomeSignInNotice extends StatelessWidget {
  const Kv1WelcomeSignInNotice({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<Kv1WelcomeCubit, Kv1WelcomeState>(
      builder: (context, state) {
        if (!state.signInPending) return const SizedBox.shrink();
        final str = S.of(context);
        final theme = Theme.of(context);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Card(
            color: theme.colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    str.kv1WelcomeTitle,
                    style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.onSecondaryContainer),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    str.kv1WelcomeSameAccount,
                    style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSecondaryContainer),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: BlocProvider.of<Kv1WelcomeCubit>(context).signInShown,
                      child: Text(str.gotIt),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Wrap the vault screen with this. After the first unlock of a returning Kee Vault 1 user it shows the welcome dialog
/// ([Kv1WelcomeDialog]) once: what is the same and what has moved.
class Kv1WelcomeListener extends StatefulWidget {
  const Kv1WelcomeListener({super.key, required this.child});

  final Widget child;

  @override
  State<Kv1WelcomeListener> createState() => _Kv1WelcomeListenerState();
}

class _Kv1WelcomeListenerState extends State<Kv1WelcomeListener> {
  bool _showing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  void _check() {
    if (!mounted || _showing) return;
    if (!BlocProvider.of<Kv1WelcomeCubit>(context).state.unlockPending) return;
    if (BlocProvider.of<VaultCubit>(context).state is! VaultLoaded) return;
    _showing = true;
    unawaited(_show());
  }

  Future<void> _show() async {
    await showDialog<void>(
      context: context,
      routeSettings: const RouteSettings(name: '/dialog/kv1Welcome'),
      builder: (context) => const Kv1WelcomeDialog(),
    );
    _showing = false;
    if (mounted) BlocProvider.of<Kv1WelcomeCubit>(context).unlockShown();
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocListener(
      listeners: [
        BlocListener<VaultCubit, VaultState>(listener: (context, state) => _check()),
        BlocListener<Kv1WelcomeCubit, Kv1WelcomeState>(listener: (context, state) => _check()),
      ],
      child: widget.child,
    );
  }
}

class Kv1WelcomeDialog extends StatelessWidget {
  const Kv1WelcomeDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return AlertDialog(
      title: Text(str.kv1WelcomeTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(str.kv1WelcomeSameAccount),
            const SizedBox(height: 12),
            Text(useWideChrome(context) ? str.kv1WelcomeMenuWide : str.kv1WelcomeMenuCompact),
          ],
        ),
      ),
      actions: [FilledButton(onPressed: () => Navigator.of(context).pop(), child: Text(str.gotIt))],
    );
  }
}
