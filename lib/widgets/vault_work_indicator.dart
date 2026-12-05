import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n.dart';
import '../vault_work/vault_work.dart';

/// How far the vault has got with one of [kinds] of work ([VaultWork.progress]), as a fraction and a label, or null
/// while it is doing none of them
(double, String)? _progressOf(VaultWorkProgress? progress, Set<VaultWorkKind> kinds, S str) {
  if (progress == null || !kinds.contains(progress.kind)) return null;
  final percent = progress.percent;
  final label = switch (progress.kind) {
    VaultWorkKind.opening => str.vaultOpeningProgress(percent),
    VaultWorkKind.saving => str.vaultSavingProgress(percent),
    VaultWorkKind.merging => str.vaultMergingProgress(percent),
    VaultWorkKind.importing => str.vaultImportingProgress(percent),
  };
  return (progress.fraction, label);
}

/// A ring around the vault's lock that fills as the vault is saved, or merged with changes from elsewhere. Without
/// anything to measure (while the vault is uploaded, for example) it turns, showing only that the app is busy, and
/// says [busyLabel].
class VaultSavingIndicator extends StatelessWidget {
  const VaultSavingIndicator({super.key, required this.busyLabel, this.progress});

  final String busyLabel;

  /// [VaultWork.progress] unless given, for tests
  final ValueListenable<VaultWorkProgress?>? progress;

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return ValueListenableBuilder<VaultWorkProgress?>(
      valueListenable: progress ?? VaultWork.progress,
      builder: (context, progress, _) {
        final current = _progressOf(progress, const {VaultWorkKind.saving, VaultWorkKind.merging}, str);
        final label = current?.$2 ?? busyLabel;
        return Tooltip(
          message: label,
          // The indicator says it already
          excludeFromSemantics: true,
          child: SizedBox.square(
            dimension: 40,
            child: Center(
              child: SizedBox.square(
                dimension: 26,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned.fill(
                      child: CircularProgressIndicator(value: current?.$1, strokeWidth: 3, semanticsLabel: label),
                    ),
                    const ExcludeSemantics(child: Icon(Icons.lock, size: 14)),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A spinner that fills as a vault is opened or imported, and turns, saying [idleLabel] (or "Opening"), meanwhile
class VaultOpeningIndicator extends StatelessWidget {
  const VaultOpeningIndicator({super.key, this.idleLabel, this.strokeWidth = 4, this.progress});

  final String? idleLabel;
  final double strokeWidth;

  /// [VaultWork.progress] unless given, for tests
  final ValueListenable<VaultWorkProgress?>? progress;

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return ValueListenableBuilder<VaultWorkProgress?>(
      valueListenable: progress ?? VaultWork.progress,
      builder: (context, progress, _) {
        final current = _progressOf(progress, const {VaultWorkKind.opening, VaultWorkKind.importing}, str);
        final label = current?.$2 ?? idleLabel ?? str.opening;
        return Tooltip(
          message: label,
          // The indicator says it already
          excludeFromSemantics: true,
          child: CircularProgressIndicator(value: current?.$1, strokeWidth: strokeWidth, semanticsLabel: label),
        );
      },
    );
  }
}
