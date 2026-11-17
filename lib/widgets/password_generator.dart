import 'dart:async';

import 'package:fluro/fluro.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:keevault/config/app.dart';
import 'package:keevault/config/routes.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/model/password_generator_profile.dart';
import 'package:keevault/password_generation.dart';
import 'package:matomo_tracker/matomo_tracker.dart';

import '../kee_clipboard.dart';
import '../current_strings.dart';
import '../generated/l10n.dart';
import 'coloured_safe_area_widget.dart';

S get _str => CurrentStrings.current;

/// The password generator. Opened with [apply] (from the entry editor's password field) it hands the password to the
/// editor. Opened without it (the standalone generator, from the menu or for Kee) it copies the password and, when the
/// vault's "Backup generated passwords" setting is on, stores a backup of it ([VaultCubit.backupGeneratedPassword]).
/// Only a copied password is backed up: one that is never used leaves nothing behind, and one applied to an entry is
/// saved in that entry.
class PasswordGeneratorWidget extends StatefulWidget {
  final Function? apply;
  const PasswordGeneratorWidget({super.key, this.apply});

  @override
  State<PasswordGeneratorWidget> createState() => _PasswordGeneratorWidgetState();
}

class _PasswordGeneratorWidgetState extends State<PasswordGeneratorWidget> with TraceableClientMixin {
  @override
  String get actionName => widget.toStringShort();

  String _currentPassword = '';
  final TextEditingController _includeTextController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final state = BlocProvider.of<GeneratorProfilesCubit>(context).state;
    if (state is GeneratorProfilesEnabled) {
      _currentPassword = _generate(state.current);
      _includeTextController.text = state.current.include;
    }
  }

  String _generate(PasswordGeneratorProfile profile) => generatePasswordForProfile(profile);

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    final borderColor = theme.brightness == Brightness.light ? Colors.grey.shade800 : Colors.grey.shade300;
    return BlocConsumer<GeneratorProfilesCubit, GeneratorProfilesState>(
      builder: (context, state) {
        final generatorState = state as GeneratorProfilesEnabled;
        return ColouredSafeArea(
          child: Scaffold(
            key: widget.key,
            appBar: AppBar(title: Text(str.createSecurePassword)),
            body: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(width: 2.0, color: borderColor),
                      borderRadius: BorderRadius.all(Radius.circular(10.0)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Center(
                        child: Text(
                          _currentPassword,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: SafeArea(
                        top: false,
                        left: false,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Padding(
                              padding: const EdgeInsets.only(bottom: 16.0),
                              child: Text(
                                '${widget.apply != null ? str.createNewPasswordApplyExplanation : str.createNewPasswordCopyExplanation} ${str.createNewPasswordConfigurationExplanation}',
                              ),
                            ),
                            _profileChooser(context, generatorState),
                            lengthChooser(context, generatorState.current),
                            presetCharChooser(context, generatorState.current),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 64.0),
                              child: additionalCharIncludes(context, generatorState.current, _includeTextController),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            floatingActionButton: FloatingActionButton.extended(
              autofocus: true,
              icon: widget.apply != null ? Icon(Icons.check) : Icon(Icons.copy),
              label: widget.apply != null ? Text(str.apply.toUpperCase()) : Text(str.alertCopy.toUpperCase()),
              onPressed: () async {
                final navigator = Navigator.of(context);
                if (widget.apply != null) {
                  widget.apply!(_currentPassword);
                } else {
                  final password = _currentPassword;
                  final backUp = _backUpLater(context);
                  await KeeClipboard.set(password, true);
                  unawaited(backUp(password));
                }
                navigator.pop(true);
              },
            ),
          ),
        );
      },
      listener: (context, state) {
        if (state is! GeneratorProfilesEnabled) return;
        final generatorState = state;
        setState(() => _currentPassword = _generate(generatorState.current));
      },
    );
  }

  /// What backs up a copied password, made while [context] is still usable. It runs after the generator has closed, so
  /// a failure is shown by the app's messenger. A password that is not backed up because the setting is off, or no
  /// vault is open, is not a failure.
  static Future<void> Function(String password) _backUpLater(BuildContext context) {
    final vaultCubit = BlocProvider.of<VaultCubit>(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failed = S.of(context).generatedPasswordBackupFailed;
    return (password) async {
      try {
        await vaultCubit.backupGeneratedPassword(password);
      } catch (e) {
        l.w('The generated password could not be backed up: ${e.runtimeType}');
        messenger?.showSnackBar(SnackBar(content: Text(failed), duration: const Duration(seconds: 8)));
      }
    };
  }

  Widget _profileChooser(BuildContext context, GeneratorProfilesEnabled generatorState) {
    final theme = Theme.of(context);
    return Card(
      elevation: 1,
      margin: const EdgeInsets.only(bottom: 16.0),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 18.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Presets', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.start,
              children: [
                Flexible(
                  child: DropdownMenu<String>(
                    initialSelection: generatorState.current.name,
                    dropdownMenuEntries: <DropdownMenuEntry<String>>[
                      ...generatorState.enabled.map(
                        (p) => DropdownMenuEntry(
                          value: p.name,
                          label: p.title,
                          labelWidget: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                        ),
                      ),
                    ],
                    onSelected: (value) {
                      if (value == null) return;
                      final cubit = BlocProvider.of<GeneratorProfilesCubit>(context);
                      final newProfile = cubit.changeCurrentProfile(value);
                      if (newProfile != null) {
                        _includeTextController.value = TextEditingValue(
                          text: newProfile.current.include,
                          selection: TextSelection.collapsed(offset: newProfile.current.include.length),
                        );
                      }
                    },
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.settings, size: 24),
                  onPressed: () async => await AppConfig.router.navigateTo(
                    context,
                    Routes.passwordPresetManager,
                    transition: TransitionType.inFromRight,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Widget lengthChooser(BuildContext context, PasswordGeneratorProfile profile) {
  final str = S.of(context);
  return Visibility(
    visible: profile.supportsLengthChoosing,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(str.genLen),
            Expanded(
              child: Slider(
                value: profile.length.toDouble(),
                min: 4.0,
                max: 100.0,
                onChanged: (double value) {
                  final cubit = BlocProvider.of<GeneratorProfilesCubit>(context);
                  cubit.changeLength(value);
                },
              ),
            ),
            Semantics(
              label: str.genLen,
              child: SizedBox(
                width: 52,
                // height: 48,
                child: TextField(
                  onChanged: (String value) {
                    final double? newValue = double.tryParse(value);
                    if (newValue != null && newValue != profile.length) {
                      final cubit = BlocProvider.of<GeneratorProfilesCubit>(context);
                      cubit.changeLength(newValue.clamp(4, 100));
                    }
                  },
                  keyboardType: TextInputType.number,
                  autocorrect: false,
                  enableSuggestions: false,
                  spellCheckConfiguration: SpellCheckConfiguration.disabled(),
                  controller: TextEditingController(text: profile.length.toStringAsFixed(0)),
                  //TODO: reduce the padding inside this field?
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

Widget additionalCharIncludes(
  BuildContext context,
  PasswordGeneratorProfile profile,
  TextEditingController controller,
) {
  final str = S.of(context);
  return Visibility(
    visible: profile.supportsCharacterChoosing,
    child: Row(
      children: [
        Padding(padding: const EdgeInsets.only(right: 12.0), child: Text(str.additionalCharacters)),
        Expanded(
          child: TextField(
            onChanged: (String value) {
              final cubit = BlocProvider.of<GeneratorProfilesCubit>(context);
              cubit.changeAdditionalChars(value);
            },
            keyboardType: TextInputType.text,
            autocorrect: false,
            enableSuggestions: false,
            spellCheckConfiguration: SpellCheckConfiguration.disabled(),
            controller: controller,
            //TODO: reduce the padding inside this field?
          ),
        ),
      ],
    ),
  );
}

Widget presetCharChooser(BuildContext context, PasswordGeneratorProfile profile) {
  return Visibility(
    visible: profile.supportsCharacterChoosing,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Container(
        alignment: Alignment.centerLeft,
        child: Wrap(
          spacing: 6.0,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 0.0,
          children: [
            FilterChip(
              visualDensity: VisualDensity.compact,
              label: Text(_str.genPsUpper),
              avatar: profile.upper ? Icon(Icons.check, size: 18) : SizedBox(width: 24),
              labelPadding: EdgeInsets.only(left: 2, right: 12),
              showCheckmark: false,
              selected: profile.upper,
              onSelected: (bool value) => _toggleCharChooser(context, upper: value),
              tooltip: PasswordGeneratorCharRanges.upper,
            ),
            FilterChip(
              visualDensity: VisualDensity.compact,
              label: Text(_str.genPsLower),
              avatar: profile.lower ? Icon(Icons.check, size: 18) : SizedBox(width: 24),
              labelPadding: EdgeInsets.only(left: 2, right: 12),
              showCheckmark: false,
              selected: profile.lower,
              onSelected: (bool value) => _toggleCharChooser(context, lower: value),
              tooltip: PasswordGeneratorCharRanges.lower,
            ),
            FilterChip(
              visualDensity: VisualDensity.compact,
              label: Text(_str.genPsDigits),
              avatar: profile.digits ? Icon(Icons.check, size: 18) : SizedBox(width: 24),
              labelPadding: EdgeInsets.only(left: 2, right: 12),
              showCheckmark: false,
              selected: profile.digits,
              onSelected: (bool value) => _toggleCharChooser(context, digits: value),
              tooltip: PasswordGeneratorCharRanges.digits,
            ),
            FilterChip(
              visualDensity: VisualDensity.compact,
              label: Text(_str.genPsSpecial),
              avatar: profile.special ? Icon(Icons.check, size: 18) : SizedBox(width: 24),
              labelPadding: EdgeInsets.only(left: 2, right: 12),
              showCheckmark: false,
              selected: profile.special,
              onSelected: (bool value) => _toggleCharChooser(context, special: value),
              tooltip: PasswordGeneratorCharRanges.special,
            ),
            FilterChip(
              visualDensity: VisualDensity.compact,
              label: Text(_str.genPsBrackets),
              avatar: profile.brackets ? Icon(Icons.check, size: 18) : SizedBox(width: 24),
              labelPadding: EdgeInsets.only(left: 2, right: 12),
              showCheckmark: false,
              selected: profile.brackets,
              onSelected: (bool value) => _toggleCharChooser(context, brackets: value),
              tooltip: PasswordGeneratorCharRanges.brackets,
            ),
            FilterChip(
              visualDensity: VisualDensity.compact,
              label: Text(_str.genPsHigh),
              avatar: profile.high ? Icon(Icons.check, size: 18) : SizedBox(width: 24),
              labelPadding: EdgeInsets.only(left: 2, right: 12),
              showCheckmark: false,
              selected: profile.high,
              onSelected: (bool value) => _toggleCharChooser(context, high: value),
              tooltip: PasswordGeneratorCharRanges.high,
            ),
            FilterChip(
              visualDensity: VisualDensity.compact,
              label: Text(_str.genPsAmbiguous),
              avatar: profile.ambiguous ? Icon(Icons.check, size: 18) : SizedBox(width: 24),
              labelPadding: EdgeInsets.only(left: 2, right: 12),
              showCheckmark: false,
              selected: profile.ambiguous,
              onSelected: (bool value) => _toggleCharChooser(context, ambiguous: value),
              tooltip: PasswordGeneratorCharRanges.ambiguous,
            ),
          ],
        ),
      ),
    ),
  );
}

void _toggleCharChooser(
  BuildContext context, {
  bool? upper,
  bool? lower,
  bool? digits,
  bool? special,
  bool? brackets,
  bool? high,
  bool? ambiguous,
}) {
  final cubit = BlocProvider.of<GeneratorProfilesCubit>(context);
  cubit.toggleCharacterSet(
    upper: upper,
    lower: lower,
    digits: digits,
    special: special,
    brackets: brackets,
    high: high,
    ambiguous: ambiguous,
  );
}
