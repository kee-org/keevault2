import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:keevault/cubit/import_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/vault_file.dart';
import 'package:keevault/widgets/bottom.dart';
import 'package:keevault/widgets/coloured_safe_area_widget.dart';
import 'package:keevault/widgets/import/import_instructions.dart';
import 'package:keevault/widgets/import/import_preview.dart';
import 'package:keevault/widgets/import/import_sources.dart';
import 'package:keevault/widgets/vault_work_indicator.dart';
import 'package:material_ui/material_ui.dart';

/// The import screen for one format (`/import/:format`): instructions, choosing the file, the password if it is
/// encrypted, the preview, and the import itself. Each screen has its own [ImportCubit].
class ImportFormatScreen extends StatelessWidget {
  final ImportFormatId format;

  /// Replaces the cubit that is normally created for this screen. For tests.
  final ImportCubit Function()? createCubit;

  const ImportFormatScreen({super.key, required this.format, this.createCubit});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<ImportCubit>(
      create: (_) => createCubit?.call() ?? ImportCubit(format),
      child: const _ImportFormatView(),
    );
  }
}

class _ImportFormatView extends StatelessWidget {
  const _ImportFormatView();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ImportCubit, ImportState>(
      builder: (context, state) {
        final cubit = context.read<ImportCubit>();
        final str = S.of(context);
        // The format follows the cubit, because a lookalike banner can switch it
        final format = cubit.format;
        final lead = wideAppBarLeading(context);
        return BlocListener<VaultCubit, VaultState>(
          // The completion screen is shown by the root route, as for the other imports
          listenWhen: (_, vaultState) => vaultState is VaultImported,
          listener: (context, _) => Navigator.of(context).popUntil((route) => route.isFirst),
          child: ColouredSafeArea(
            child: Scaffold(
              appBar: AppBar(
                leading: lead.leading,
                leadingWidth: lead.leadingWidth,
                title: Text(importFormatDisplayName(str, format)),
              ),
              body: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: SafeArea(
                    top: false,
                    left: false,
                    child: BlocBuilder<VaultCubit, VaultState>(
                      builder: (context, vaultState) => _ImportBody(
                        cubit: cubit,
                        state: state,
                        destination: vaultState is VaultLoaded ? vaultState.vault : null,
                      ),
                    ),
                  ),
                ),
              ),
              bottomNavigationBar: mainBottomBar(context),
            ),
          ),
        );
      },
    );
  }
}

class _ImportBody extends StatelessWidget {
  final ImportCubit cubit;
  final ImportState state;

  /// The vault files are added to, or null when the vault cannot take an import right now.
  final LocalVaultFile? destination;

  const _ImportBody({required this.cubit, required this.state, required this.destination});

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final format = cubit.format;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ImportInstructions(format: format),
        const SizedBox(height: 16),
        _Notice(text: str.importPlaintextWarning, icon: Icons.warning_amber_rounded, error: true),
        const SizedBox(height: 16),
        FilledButton.icon(
          icon: const Icon(Icons.folder_open),
          label: Text(str.importChooseFile),
          onPressed: destination == null ? null : () => unawaited(cubit.pickFile()),
        ),
        const SizedBox(height: 16),
        ..._stateArea(context, str),
      ],
    );
  }

  List<Widget> _stateArea(BuildContext context, S str) {
    final state = this.state;
    if (state is ImportReading) {
      return [_Progress(text: str.importReading)];
    }
    if (state is ImportNeedsPassword) {
      return [
        _PasswordPrompt(
          wrongPassword: state.wrongPassword,
          onSubmit: (password) => unawaited(cubit.submitPassword(password)),
        ),
      ];
    }
    if (state is ImportInProgress) {
      return [_Progress(text: str.importing)];
    }
    if (state is ImportFailed) {
      return [
        ..._lookalike(str, state.lookalike),
        _Notice(
          text: importErrorMessage(str, ImportFormatException(state.code, detail: state.detail)),
          icon: Icons.error_outline,
          error: true,
        ),
        const SizedBox(height: 8),
        TextButton(onPressed: () => unawaited(_chooseDifferentFile()), child: Text(str.importChooseDifferentFile)),
      ];
    }
    if (state is ImportPreviewReady) {
      final destination = this.destination;
      final itemCount = state.batch.items.length;
      return [
        ..._lookalike(str, state.lookalike),
        ImportPreview(state: state),
        const SizedBox(height: 16),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8.0,
          runSpacing: 8.0,
          children: [
            TextButton(onPressed: () => unawaited(_chooseDifferentFile()), child: Text(str.importChooseDifferentFile)),
            if (itemCount > 0)
              FilledButton(
                onPressed: destination == null
                    ? null
                    : () => _confirm(context, destination, importFormatDisplayName(str, cubit.format)),
                child: Text(str.importConfirm(itemCount)),
              ),
          ],
        ),
      ];
    }
    return const [];
  }

  /// The "looks like" banner with its switch button, followed by a gap, or nothing when there is no lookalike.
  List<Widget> _lookalike(S str, ImportFormatId? lookalike) {
    if (lookalike == null) return const [];
    return [
      _LookalikeBanner(
        name: importFormatDisplayName(str, lookalike),
        onSwitch: () => unawaited(cubit.switchFormat(lookalike)),
      ),
      const SizedBox(height: 16),
    ];
  }

  Future<void> _chooseDifferentFile() async {
    cubit.reset();
    await cubit.pickFile();
  }

  void _confirm(BuildContext context, LocalVaultFile destination, String sourceName) {
    final vaultCubit = context.read<VaultCubit>();
    unawaited(cubit.confirm(vaultCubit: vaultCubit, destination: destination, sourceName: sourceName));
  }
}

class _Progress extends StatelessWidget {
  final String text;

  const _Progress({required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        // Fills while the entries are imported into the vault
        SizedBox(width: 24, height: 24, child: VaultOpeningIndicator(idleLabel: text, strokeWidth: 2.5)),
        const SizedBox(width: 12),
        Expanded(child: Text(text)),
      ],
    );
  }
}

/// A boxed message with an icon. Used for the plaintext warning and for errors.
class _Notice extends StatelessWidget {
  final String text;
  final IconData icon;
  final bool error;

  const _Notice({required this.text, required this.icon, this.error = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final background = error ? theme.colorScheme.errorContainer : theme.colorScheme.surfaceContainerHighest;
    final foreground = error ? theme.colorScheme.onErrorContainer : theme.colorScheme.onSurface;
    return Container(
      padding: const EdgeInsets.all(12.0),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(8.0)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: foreground),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: theme.textTheme.bodyMedium?.copyWith(color: foreground)),
          ),
        ],
      ),
    );
  }
}

class _LookalikeBanner extends StatelessWidget {
  final String name;
  final VoidCallback onSwitch;

  const _LookalikeBanner({required this.name, required this.onSwitch});

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return Container(
      padding: const EdgeInsets.all(12.0),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8.0),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(str.importLooksLike(name)),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton(onPressed: onSwitch, child: Text(str.importAsFormat(name))),
          ),
        ],
      ),
    );
  }
}

/// Asks for the password of an encrypted file. The password is passed on and not kept by the screen.
class _PasswordPrompt extends StatefulWidget {
  final bool wrongPassword;
  final void Function(String password) onSubmit;

  const _PasswordPrompt({required this.wrongPassword, required this.onSubmit});

  @override
  State<_PasswordPrompt> createState() => _PasswordPromptState();
}

class _PasswordPromptState extends State<_PasswordPrompt> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final password = _controller.text;
    if (password.isEmpty) return;
    _controller.clear();
    widget.onSubmit(password);
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(str.importPasswordPrompt),
        const SizedBox(height: 12),
        TextField(
          controller: _controller,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: str.importPasswordLabel,
            errorText: widget.wrongPassword ? str.importWrongPassword : null,
          ),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: FilledButton(onPressed: _submit, child: Text(str.unlock)),
        ),
      ],
    );
  }
}
