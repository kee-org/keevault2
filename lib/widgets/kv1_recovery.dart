import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../config/platform_capabilities.dart';
import '../cubit/account_cubit.dart';
import '../cubit/kv1_recovery_cubit.dart';
import '../cubit/vault_cubit.dart';
import '../generated/l10n.dart';

/// Web only: starts the recovery of changes that Kee Vault 1 never uploaded (see [Kv1RecoveryCubit]) once the account's
/// vault is open and idle, and tells the user when something was recovered. Wrap the vault screen with it.
class Kv1RecoveryListener extends StatefulWidget {
  const Kv1RecoveryListener({super.key, required this.child});

  final Widget child;

  @override
  State<Kv1RecoveryListener> createState() => _Kv1RecoveryListenerState();
}

class _Kv1RecoveryListenerState extends State<Kv1RecoveryListener> {
  @override
  void initState() {
    super.initState();
    if (PlatformCapabilities.current.supportsKv1DataRecovery) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    }
  }

  void _check() {
    if (!mounted) return;
    final vaultState = BlocProvider.of<VaultCubit>(context).state;
    if (vaultState is! VaultLoaded || VaultCubit.isBusyState(vaultState)) return;
    final accountState = BlocProvider.of<AccountCubit>(context).state;
    // Only with a full sign-in: the merged vault is uploaded straight away, and the account must be in good standing
    if (accountState is! AccountAuthenticated ||
        accountState is AccountExpired ||
        accountState is AccountEmailNotVerified ||
        accountState is AccountEmailChangeRequested) {
      return;
    }
    unawaited(BlocProvider.of<Kv1RecoveryCubit>(context).check(accountState.user));
  }

  @override
  Widget build(BuildContext context) {
    if (!PlatformCapabilities.current.supportsKv1DataRecovery) return widget.child;
    return MultiBlocListener(
      listeners: [
        BlocListener<VaultCubit, VaultState>(listener: (context, state) => _check()),
        BlocListener<Kv1RecoveryCubit, Kv1RecoveryState>(
          listener: (context, state) {
            if (state is Kv1RecoveryCompleted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(S.of(context).kv1RecoveredChanges), duration: const Duration(seconds: 8)),
              );
              BlocProvider.of<Kv1RecoveryCubit>(context).acknowledge();
            }
          },
        ),
      ],
      child: widget.child,
    );
  }
}

/// Shown above the vault while changes from Kee Vault 1 are being recovered, or when the user has to decide what to do.
class Kv1RecoveryBanner extends StatelessWidget {
  const Kv1RecoveryBanner({super.key});

  @override
  Widget build(BuildContext context) {
    if (!PlatformCapabilities.current.supportsKv1DataRecovery) return const SizedBox.shrink();
    return BlocBuilder<Kv1RecoveryCubit, Kv1RecoveryState>(
      builder: (context, state) {
        final str = S.of(context);
        final cubit = BlocProvider.of<Kv1RecoveryCubit>(context);
        if (state is Kv1RecoveryInProgress) {
          return MaterialBanner(
            leading: const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 3)),
            content: Text(str.kv1RecoveryInProgress),
            actions: const [SizedBox.shrink()],
          );
        } else if (state is Kv1RecoveryPasswordRequired) {
          return MaterialBanner(
            leading: const Icon(Icons.history),
            content: Text(str.kv1RecoveryPasswordRequired),
            actions: [
              TextButton(onPressed: () => unawaited(cubit.skip()), child: Text(str.kv1RecoverySkip)),
              TextButton(onPressed: () => unawaited(cubit.downloadFile()), child: Text(str.kv1RecoveryDownloadFile)),
              FilledButton(
                onPressed: () => unawaited(_askForPassword(context, cubit, state.lastAttemptFailed)),
                child: Text(str.kv1RecoveryEnterOldPassword),
              ),
            ],
          );
        } else if (state is Kv1RecoveryUnmergeable) {
          return MaterialBanner(
            leading: const Icon(Icons.history),
            content: Text(str.kv1RecoveryUnmergeable),
            actions: [
              TextButton(onPressed: () => unawaited(cubit.skip()), child: Text(str.kv1RecoverySkip)),
              FilledButton(onPressed: () => unawaited(cubit.downloadFile()), child: Text(str.kv1RecoveryDownloadFile)),
            ],
          );
        }
        return const SizedBox.shrink();
      },
    );
  }

  static Future<void> _askForPassword(BuildContext context, Kv1RecoveryCubit cubit, bool lastAttemptFailed) async {
    final password = await showDialog<String>(
      context: context,
      routeSettings: const RouteSettings(name: '/dialog/kv1RecoveryPassword'),
      builder: (context) => _OldPasswordDialog(showError: lastAttemptFailed, failedPassword: cubit.failedPassword),
    );
    if (password == null) cubit.forgetFailedPassword();
    if (password != null && password.isNotEmpty) await cubit.submitOldPassword(password);
  }
}

class _OldPasswordDialog extends StatefulWidget {
  const _OldPasswordDialog({required this.showError, this.failedPassword});

  final bool showError;
  final String? failedPassword;

  @override
  State<_OldPasswordDialog> createState() => _OldPasswordDialogState();
}

class _OldPasswordDialogState extends State<_OldPasswordDialog> {
  late final _controller = TextEditingController.fromValue(
    TextEditingValue(
      text: widget.failedPassword ?? '',
      selection: TextSelection(baseOffset: 0, extentOffset: widget.failedPassword?.length ?? 0),
    ),
  );
  bool _obscured = true;
  late bool _showError = widget.showError;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return AlertDialog(
      title: Text(str.kv1RecoveryEnterOldPassword),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_showError)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(str.kv1RecoveryWrongPassword, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          TextField(
            controller: _controller,
            autofocus: true,
            obscureText: _obscured,
            enableSuggestions: false,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: str.password,
              suffixIcon: IconButton(
                icon: Icon(_obscured ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _obscured = !_obscured),
              ),
            ),
            onChanged: (_) {
              if (_showError) setState(() => _showError = false);
            },
            onSubmitted: (value) => Navigator.of(context).pop(value),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(str.alertCancel)),
        FilledButton(onPressed: () => Navigator.of(context).pop(_controller.text), child: Text(str.kv1RecoveryRecover)),
      ],
    );
  }
}
