import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../cubit/vault_cubit.dart';
import '../generated/l10n.dart';
import 'coloured_safe_area_widget.dart';

/// Shows [child], a page reached by a route, only while the vault allows it, and otherwise a page asking the user to
/// unlock the vault. Locking the vault already clears the pages pushed over it, and the buttons that lead to these
/// pages are hidden while it is locked, so this is the last line of defence against a way in that was missed.
class VaultGate extends StatelessWidget {
  /// For pages about the open vault or the device (settings and the like): the vault must be open
  const VaultGate.unlocked({super.key, required this.child}) : _allowed = _isUnlocked;

  /// For pages about the account that are needed before there is a vault to unlock (a new or expired subscription, say):
  /// anything but a locked vault
  const VaultGate.notLocked({super.key, required this.child}) : _allowed = _isNotLocked;

  final Widget child;
  final bool Function(VaultState state) _allowed;

  static bool _isUnlocked(VaultState state) => state is VaultLoaded;
  static bool _isNotLocked(VaultState state) => !VaultCubit.isLockedState(state);

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<VaultCubit, VaultState>(
      buildWhen: (previous, current) => _allowed(previous) != _allowed(current),
      builder: (context, state) {
        if (_allowed(state)) return child;
        return ColouredSafeArea(
          child: Scaffold(
            appBar: AppBar(),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Text(S.of(context).vaultLockedUnavailable, textAlign: TextAlign.center),
              ),
            ),
          ),
        );
      },
    );
  }
}
