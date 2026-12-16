import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../cubit/account_cubit.dart';
import '../cubit/vault_cubit.dart';
import '../generated/l10n.dart';
import '../vault_backend/user.dart';

/// Shown above the vault while synchronising waits for the user's password ([VaultSyncCredentialsRequired]). The vault
/// stays usable: the password is only asked for when the user chooses, in a dialog that can be cancelled, so being
/// unable to reach the server or not having the password to hand never stops anyone using what is on this device.
class SyncCredentialsBanner extends StatelessWidget {
  const SyncCredentialsBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<VaultCubit, VaultState>(
      buildWhen: (previous, current) =>
          (previous is VaultSyncCredentialsRequired) != (current is VaultSyncCredentialsRequired),
      builder: (context, state) {
        if (state is! VaultSyncCredentialsRequired) return const SizedBox.shrink();
        final str = S.of(context);
        return MaterialBanner(
          leading: const Icon(Icons.sync_lock),
          content: Text(str.syncPasswordBanner),
          actions: [
            FilledButton(
              onPressed: () => unawaited(showSyncPasswordDialog(context)),
              child: Text(str.syncPasswordBannerAction),
            ),
          ],
        );
      },
    );
  }
}

/// Asks for the password and retries the sync that is waiting for it
Future<void> showSyncPasswordDialog(BuildContext context) {
  final vaultCubit = BlocProvider.of<VaultCubit>(context);
  final user = BlocProvider.of<AccountCubit>(context).currentUserIfKnown;
  return showDialog<void>(
    context: context,
    routeSettings: const RouteSettings(name: '/dialog/syncPassword'),
    builder: (context) => SyncPasswordDialog(
      attempt: (password) => user == null ? Future.value(false) : submitSyncPassword(vaultCubit, user, password),
    ),
  );
}

/// Retries the refresh or upload that waits for the password, with [password]. True once synchronising no longer waits
/// for the password (it worked, or failed for another reason, which is shown as usual); false if the password was
/// not accepted.
Future<bool> submitSyncPassword(VaultCubit vaultCubit, User user, String password) async {
  final s = vaultCubit.state;
  switch (s) {
    case VaultRefreshCredentialsRequired():
      await vaultCubit.refresh(user, overridePasswordRemote: password, recovery: s.recovery);
    case VaultUploadCredentialsRequired():
      await vaultCubit.upload(user, s.vault, overridePasswordRemote: password, recovery: s.recovery);
    default:
      return true;
  }
  return vaultCubit.state is! VaultSyncCredentialsRequired;
}

/// The password prompt for [SyncCredentialsBanner]. Stays open while the password is tried, and says so if it was not
/// accepted. Cancel leaves the vault as it is.
class SyncPasswordDialog extends StatefulWidget {
  const SyncPasswordDialog({super.key, required this.attempt});

  /// Tries the password. True when the dialog can close.
  final Future<bool> Function(String password) attempt;

  @override
  State<SyncPasswordDialog> createState() => _SyncPasswordDialogState();
}

class _SyncPasswordDialogState extends State<SyncPasswordDialog> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  bool _obscured = true;
  bool _busy = false;
  bool _failed = false;

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final password = _controller.text;
    if (_busy || password.isEmpty) return;
    setState(() => _busy = true);
    var accepted = false;
    try {
      accepted = await widget.attempt(password);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _failed = !accepted;
        });
      }
    }
    if (!mounted) return;
    if (accepted) {
      Navigator.of(context).pop();
    } else {
      // Kept for fixing a typo, and selected so that typing replaces it
      _controller.selection = TextSelection(baseOffset: 0, extentOffset: _controller.text.length);
      // The field lost focus by being disabled during the attempt, and can take it back once it has been rebuilt
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNode.requestFocus();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(str.reenterYourPassword),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(bottom: 16), child: Text(str.syncPasswordDialogExplanation)),
          TextField(
            controller: _controller,
            focusNode: _focusNode,
            autofocus: true,
            enabled: !_busy,
            obscureText: _obscured,
            enableSuggestions: false,
            autocorrect: false,
            keyboardType: TextInputType.visiblePassword,
            onChanged: (_) {
              if (_failed) setState(() => _failed = false);
            },
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: str.password,
              errorText: _failed ? str.syncPasswordNotAccepted : null,
              errorMaxLines: 3,
              suffixIcon: IconButton(
                icon: Icon(_obscured ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _obscured = !_obscured),
              ),
            ),
            onSubmitted: (_) => unawaited(_submit()),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(str.alertCancel)),
        FilledButton(
          onPressed: _busy ? null : () => unawaited(_submit()),
          child: _busy
              ? SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: theme.colorScheme.onSurface),
                )
              : Text(str.syncPasswordSubmit),
        ),
      ],
    );
  }
}
