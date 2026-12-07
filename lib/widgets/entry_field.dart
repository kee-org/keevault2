import 'dart:async';

import 'package:base32/base32.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:kdbx/kdbx.dart' as kdbx show FieldType;
import 'package:kdbx/kdbx.dart' hide FieldType;
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/model/entry.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';

import 'package:clock/clock.dart';
import 'package:keevault/model/field.dart';
import 'package:otp/otp.dart';

import '../kee_clipboard.dart';
import '../otpauth.dart';
import '../generated/l10n.dart';
import 'dialog_utils.dart';
import 'entry.dart';
import 'field_actions_menu.dart';
import 'entry_totp.dart';
import '../extension_methods.dart';

class EntryField extends StatefulWidget {
  const EntryField({
    super.key,
    required this.fieldType,
    required this.entry,
    required this.field,
    required this.onDelete,
    required this.onChangeIcon,
  });

  final FieldType fieldType;
  final EditEntryViewModel entry;
  final FieldViewModel field;
  final VoidCallback onDelete;

  // This technically relates to an entry operation rather than field operation but the layout of the
  // app may lead some users to expect to find it in the menu for the Title field.
  final VoidCallback onChangeIcon;

  @override
  State<EntryField> createState() =>
      // Ignoring because I can't work out why this can be a problem
      // ignore: no_logic_in_create_state
      fieldType == FieldType.otp
      ? _OtpEntryFieldState()
      : fieldType == FieldType.checkbox
      ? _SwitchEntryFieldState()
      : _EntryTextFieldState();
}

class _SwitchEntryFieldState extends _EntryFieldState {
  bool _checked = false;

  @override
  void initState() {
    super.initState();
    if (widget.field.browserModel!.value == 'KEEFOX_CHECKED_FLAG_TRUE') {
      _checked = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    l.d('building ${widget.key} ($_checked)');
    return ResponsiveFieldRow<EntryAction>(
      padding: const EdgeInsets.only(right: 16),
      editor: ListTile(
        title: Text(widget.field.name?.nullIfBlank() ?? '[no name]'),
        leading: Switch(
          key: _formFieldKey,
          value: _checked,
          onChanged: (bool? value) {
            final cubit = BlocProvider.of<EntryCubit>(context);
            cubit.updateField(
              null,
              widget.field.browserModel!.name,
              value: value! ? PlainValue('KEEFOX_CHECKED_FLAG_TRUE') : PlainValue('KEEFOX_CHECKED_FLAG_FALSE'),
              browserModel: widget.field.browserModel!.copyWith(
                value: value ? 'KEEFOX_CHECKED_FLAG_TRUE' : 'KEEFOX_CHECKED_FLAG_FALSE',
              ),
            );
            _checked = value;
          },
        ),
      ),
      actions: _buildFieldActions(context),
      onSelected: (action) => unawaited(_handleMenuEntrySelected(context, action)),
    );
  }

  Future<void> _handleMenuEntrySelected(BuildContext context, EntryAction entryAction) async {
    final str = S.of(context);
    switch (entryAction) {
      case EntryAction.rename:
        final cubit = BlocProvider.of<EntryCubit>(context);
        final newName = await SimplePromptDialog(
          title: str.renamingField,
          labelText: str.renameFieldEnterNewName,
          initialValue: widget.field.name,
        ).show(context);
        if (newName != null && isPasskeyStringName(newName)) {
          if (context.mounted) {
            await DialogUtils.showSimpleAlertDialog(
              context,
              str.renamingField,
              str.fieldNameReserved,
              routeAppend: 'fieldNameReserved',
            );
          }
        } else if (newName != null) {
          cubit.renameField(widget.field.key, widget.field.browserModel?.name, newName);
        }
        break;
      case EntryAction.delete:
        widget.onDelete();
        break;
      default:
        break;
    }
  }

  List<FieldAction<EntryAction>> _buildFieldActions(BuildContext context) {
    final str = S.of(context);
    if (!widget.field.keyChangeable) {
      return const [];
    }
    return [
      FieldAction(value: EntryAction.rename, icon: Icons.edit, label: str.tagRename),
      FieldAction(value: EntryAction.delete, icon: Icons.delete, label: str.detDelEntry),
    ];
  }

  @override
  void dispose() {
    l.d('EntryFieldState.dispose() - ${widget.key} (${widget.field.key})');
    super.dispose();
  }
}

abstract class _EntryFieldState extends State<EntryField> {
  final GlobalKey _formFieldKey = GlobalKey();
}

class _EntryTextFieldState extends _EntryFieldState implements FieldDelegate {
  late TextEditingController _controller;
  bool _isValueObscured = false;
  final FocusNode _focusNode = FocusNode();

  bool get _isProtected => widget.field.value is ProtectedValue;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_focusNodeChanged);

    final isUsernameField = widget.field.key?.key == KdbxKeyCommon.KEY_USER_NAME;
    if (isUsernameField) {
      _focusNode.addListener(() {
        if (_focusNode.hasFocus) {
          _updateAutocompleteSuggestions(context);
        } else {
          _removeAutocompleteOverlay();
        }
      });
    }
    _initController();
  }

  void _initController() {
    if ((widget.field.value is ProtectedValue || widget.field.protect == true) &&
        widget.field.value.getText().isNotEmpty) {
      _isValueObscured = true;
    } else {
      _isValueObscured = false;
    }
    _controller = TextEditingController(text: widget.field.textValue);
  }

  // Shared by the text field and the suggestion overlay so that a pointer-down on a suggestion is not treated as a tap
  // outside the field (which unfocuses it on web/desktop and would remove the overlay before the tap completes).
  final Object _autocompleteTapGroup = Object();
  OverlayEntry? _autocompleteOverlay;
  List<String> _filteredUsernames = [];
  bool _showAutocomplete = false;

  void _showAutocompleteOverlay(BuildContext context) {
    if (_autocompleteOverlay != null) {
      _removeAutocompleteOverlay();
    }
    final overlay = Overlay.of(context);
    // Find the RenderBox of the TextFormField
    final box = _formFieldKey.currentContext?.findRenderObject() as RenderBox?;
    final offset = box?.localToGlobal(Offset.zero) ?? Offset.zero;
    final width = box?.size.width ?? 300;
    _autocompleteOverlay = OverlayEntry(
      builder: (context) => Positioned(
        left: offset.dx,
        top: offset.dy + (box?.size.height ?? 56),
        width: width,
        child: TapRegion(
          groupId: _autocompleteTapGroup,
          child: Material(
            elevation: 4.0,
            color: Theme.of(context).colorScheme.surfaceContainer,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.4),
              child: ListView.builder(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: _filteredUsernames.length,
                itemBuilder: (context, index) {
                  final option = _filteredUsernames[index];
                  return ListTile(
                    title: Text(option),
                    onTap: () {
                      setState(() {
                        _controller.text = option;
                        _controller.selection = TextSelection.fromPosition(TextPosition(offset: option.length));
                        _showAutocomplete = false;
                        _filteredUsernames = [];
                        _removeAutocompleteOverlay();
                        _focusNode.unfocus();
                        _onUsernameChanged(option);
                      });
                    },
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(_autocompleteOverlay!);
  }

  void _removeAutocompleteOverlay() {
    _autocompleteOverlay?.remove();
    _autocompleteOverlay = null;
  }

  void _updateAutocompleteSuggestions(BuildContext context) {
    final cubit = BlocProvider.of<AutocompleteCubit>(context, listen: false);
    final usernamesState = cubit.state;
    List<String> usernames = [];
    if (usernamesState is AutocompleteUsernamesLoaded) {
      usernames = usernamesState.usernames;
    }
    final input = _controller.text.trim();
    if (_focusNode.hasFocus) {
      if (input.isEmpty) {
        _filteredUsernames = usernames;
      } else {
        final lcInput = input.toLowerCase();
        _filteredUsernames = usernames.where((u) => u != lcInput && u.toLowerCase().contains(lcInput)).toList();
      }
      _showAutocomplete = _filteredUsernames.isNotEmpty;
    } else {
      _showAutocomplete = false;
      _filteredUsernames = [];
    }
    if (_showAutocomplete) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Focus is applied asynchronously (e.g. after picking a suggestion) so by now the field may have lost focus,
        // or been disposed, and nothing else would remove an overlay inserted at this point.
        if (!mounted || !_focusNode.hasFocus || !_showAutocomplete) return;
        _showAutocompleteOverlay(context);
      });
    } else {
      _removeAutocompleteOverlay();
    }
  }

  void _onUsernameChanged(String? value) {
    _updateAutocompleteSuggestions(context);
    final StringValue? newValue = value == null
        ? null
        : _isProtected
        ? ProtectedValue.fromString(value)
        : PlainValue(value);
    final cubit = BlocProvider.of<EntryCubit>(context);
    if (widget.field.fieldStorage == FieldStorage.JSON) {
      if (widget.field.browserModel!.value == value) {
        // Flutter can call onChange when no changes have occurred!
        return;
      }
      cubit.updateField(
        null,
        widget.field.browserModel!.name,
        value: newValue,
        browserModel: widget.field.browserModel!.copyWith(value: value),
      );
    } else {
      if (widget.field.value.getText() == value) {
        // Flutter can call onChange when no changes have occurred!
        return;
      }
      cubit.updateField(widget.field.key, null, value: newValue);
    }
  }

  @override
  Widget build(BuildContext context) {
    l.d('building ${widget.key} ($_isValueObscured)');
    final str = S.of(context);
    final isUsernameField = widget.field.key?.key == KdbxKeyCommon.KEY_USER_NAME;
    Widget fieldEditor;
    if (isUsernameField) {
      fieldEditor = StringEntryFieldEditor(
        onChange: _onUsernameChanged,
        fieldKey: widget.field.key,
        controller: _controller,
        formFieldKey: _formFieldKey,
        focusNode: _focusNode,
        tapRegionGroupId: _autocompleteTapGroup,
        delegate: this,
        field: widget.field,
      );
    } else {
      fieldEditor = _buildEntryFieldEditor();
    }
    return Dismissible(
      key: ValueKey(widget.field.key),
      background: Container(
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[const Icon(Icons.content_copy), const SizedBox(height: 4), Text(str.alertCopy)],
            ),
            Spacer(),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[const Icon(Icons.content_copy), const SizedBox(height: 4), Text(str.alertCopy)],
            ),
          ],
        ),
      ),
      confirmDismiss: (direction) async {
        await copyValue();
        return false;
      },
      child: ResponsiveFieldRow<EntryAction>(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        editor: fieldEditor,
        actions: _buildFieldActions(context),
        onSelected: (action) => unawaited(_handleMenuEntrySelected(context, action)),
      ),
    );
  }

  void _focusNodeChanged() {
    // // For username field, trigger loading suggestions when focused
    // final isUsernameField = widget.field.key?.key == KdbxKeyCommon.KEY_USER_NAME;
    // if (isUsernameField && _focusNode.hasFocus) {
    //   final autocompleteCubit = BlocProvider.of<AutocompleteCubit>(context, listen: false);
    //   autocompleteCubit.loadUsernames();
    // }
    if (!_isProtected) {
      return;
    }
  }

  Future<void> _handleMenuEntrySelected(BuildContext context, EntryAction entryAction) async {
    final str = S.of(context);
    switch (entryAction) {
      case EntryAction.copy:
        await copyValue();
        break;
      case EntryAction.copyRawData:
        // only used by [_OtpEntryFieldState]
        throw UnsupportedError('Field does not support this action.');
      case EntryAction.rename:
        final cubit = BlocProvider.of<EntryCubit>(context);
        final newName = await SimplePromptDialog(
          title: str.renamingField,
          labelText: str.renameFieldEnterNewName,
          initialValue: widget.field.name,
        ).show(context);
        if (newName != null && isPasskeyStringName(newName)) {
          if (context.mounted) {
            await DialogUtils.showSimpleAlertDialog(
              context,
              str.renamingField,
              str.fieldNameReserved,
              routeAppend: 'fieldNameReserved',
            );
          }
        } else if (newName != null) {
          cubit.renameField(widget.field.key, widget.field.browserModel?.name, newName);
        }
        break;
      case EntryAction.protect:
        if (_isProtected) {
          final cubit = BlocProvider.of<EntryCubit>(context);
          if (widget.field.fieldStorage == FieldStorage.JSON) {
            cubit.updateField(
              null,
              widget.field.browserModel!.name,
              value: PlainValue(widget.field.textValue),
              browserModel: widget.field.browserModel!.copyWith(
                type: kdbx.FieldType.Text,
                value: widget.field.textValue,
              ),
              protect: false,
            );
          } else {
            cubit.updateField(widget.field.key, null, value: PlainValue(widget.field.textValue), protect: false);
          }
        } else {
          final cubit = BlocProvider.of<EntryCubit>(context);
          if (widget.field.fieldStorage == FieldStorage.JSON) {
            cubit.updateField(
              null,
              widget.field.browserModel!.name,
              value: ProtectedValue.fromString(widget.field.textValue),
              browserModel: widget.field.browserModel!.copyWith(
                type: kdbx.FieldType.Password,
                value: widget.field.textValue,
              ),
              protect: true,
            );
          } else {
            cubit.updateField(
              widget.field.key,
              null,
              value: ProtectedValue.fromString(widget.field.textValue),
              protect: true,
            );
          }
        }
        setState(() {
          if (_isProtected) {
            _isValueObscured = false;
          } else if (widget.field.textValue.isNotEmpty) {
            _isValueObscured = true;
          }
        });
        break;
      case EntryAction.delete:
        widget.onDelete();
        break;
      case EntryAction.changeIcon:
        widget.onChangeIcon();
        break;
      case EntryAction.openInBrowser:
        if (widget.field.textValue.isNotEmpty) {
          await DialogUtils.openUrl(widget.field.textValue);
        }
        break;
    }
  }

  /// The actions of a text field, in menu order. The first (copy) is the immutable group; the rest are mutable and
  /// start after a divider, but only when there is more than one of them.
  List<FieldAction<EntryAction>> _buildFieldActions(BuildContext context) {
    final str = S.of(context);
    final mutableActions = <FieldAction<EntryAction>>[];

    if (widget.field.name == KdbxKeyCommon.KEY_TITLE) {
      mutableActions.add(
        FieldAction(value: EntryAction.changeIcon, icon: Icons.check_box_outline_blank_rounded, label: str.detSetIcon),
      );
    }

    if (widget.field.name == KdbxKeyCommon.KEY_URL && widget.field.textValue.isNotEmpty) {
      mutableActions.add(
        FieldAction(value: EntryAction.openInBrowser, icon: Icons.open_in_new, label: str.openInBrowser),
      );
    }

    if (widget.field.protectionChangeable) {
      mutableActions.add(
        FieldAction(
          value: EntryAction.protect,
          icon: _isProtected ? Icons.no_encryption : Icons.enhanced_encryption,
          label: _isProtected ? str.unprotectField : str.protectField,
        ),
      );
    }
    if (widget.field.keyChangeable) {
      mutableActions.add(FieldAction(value: EntryAction.rename, icon: Icons.edit, label: str.tagRename));
    }
    if (widget.field.keyChangeable || widget.field.isTotp) {
      mutableActions.add(FieldAction(value: EntryAction.delete, icon: Icons.delete, label: str.detDelEntry));
    }

    if (mutableActions.length > 1) {
      mutableActions[0] = mutableActions[0].copyWith(dividerBefore: true);
    }
    return [FieldAction(value: EntryAction.copy, icon: Icons.content_copy, label: str.alertCopy), ...mutableActions];
  }

  @override
  Future<void> openUrl() async {
    throw Exception('not implemented');
  }

  Future<bool> copyValue() async {
    final sm = ScaffoldMessenger.of(context);
    final str = S.of(context);
    final isSensitive = widget.field.value is ProtectedValue || widget.field.protect == true;
    final userNotified = await KeeClipboard.set(widget.field.textValue, isSensitive);
    if (!userNotified) {
      sm.showSnackBar(
        SnackBar(
          content: Row(mainAxisAlignment: MainAxisAlignment.center, children: [Text(str.detFieldCopied)]),
          duration: Duration(seconds: 3),
        ),
      );
    }
    return true;
  }

  Widget _buildEntryFieldEditor() => _isValueObscured && widget.field.textValue.isEmpty == false
      ? _buildObscuredEntryFieldEditor()
      : _buildStringEntryFieldEditor();

  Widget _buildObscuredEntryFieldEditor() {
    return ObscuredEntryFieldEditor(
      onPressed: () {
        setState(() {
          _controller.text = widget.field.textValue;
          _controller.selection = TextSelection(baseOffset: 0, extentOffset: _controller.text.length);
          _isValueObscured = false;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _focusNode.requestFocus();
            l.d('requesting focus.');
          });
        });
      },
      field: widget.field,
    );
  }

  Widget _buildStringEntryFieldEditor() {
    return StringEntryFieldEditor(
      onChange: (value) {
        final StringValue? newValue = value == null
            ? null
            : _isProtected
            ? ProtectedValue.fromString(value)
            : PlainValue(value);
        final cubit = BlocProvider.of<EntryCubit>(context);
        if (widget.field.fieldStorage == FieldStorage.JSON) {
          if (widget.field.browserModel!.value == value) {
            // Flutter can call onChange when no changes have occurred!
            return;
          }
          cubit.updateField(
            null,
            widget.field.browserModel!.name,
            value: newValue,
            browserModel: widget.field.browserModel!.copyWith(value: value),
          );
        } else {
          if (widget.field.value.getText() == value) {
            // Flutter can call onChange when no changes have occurred!
            return;
          }
          cubit.updateField(widget.field.key, null, value: newValue);
        }
      },
      fieldKey: widget.field.key,
      controller: _controller,
      formFieldKey: _formFieldKey,
      focusNode: _focusNode,
      delegate: this,
      field: widget.field,
    );
  }

  @override
  void dispose() {
    l.d('EntryFieldState.dispose() - ${widget.key} (${widget.field.key})');
    _removeAutocompleteOverlay();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }
}

class _OtpEntryFieldState extends _EntryTextFieldState {
  Timer? _timer;

  String _currentOtp = '';

  String? _errorMessage;

  // elapsed seconds since the last period change.
  int _elapsed = 0;

  // period in seconds how often the otp changes.
  int _period = 30;

  OtpAuth _getOtpAuth() {
    final value = widget.field.textValue;
    if (value.isEmpty) {
      return throw FormatException('OTP Field contains no data.', value);
    }
    if (value.startsWith('otpauth:')) {
      return OtpAuth.fromUri(Uri.parse(value));
    }

    throw FormatException('Unknown format for OTP', value);
  }

  void _updateOtp() {
    try {
      final otpAuth = _getOtpAuth();
      final secretBase32 = base32.encode(otpAuth.secret);
      final now = clock.now().millisecondsSinceEpoch;
      final totpCode = OTP.generateTOTPCodeString(
        secretBase32,
        now,
        algorithm: otpAuth.algorithm,
        length: otpAuth.digits,
        interval: otpAuth.period,
        // do not pad OTP secret if it is not of correct length.
        isGoogle: true,
      );
      setState(() {
        _elapsed = (now ~/ 1000) % otpAuth.period;
        _period = otpAuth.period;
        _currentOtp = totpCode;
        _errorMessage = null;
      });
    } on FormatException catch (e, stackTrace) {
      l.e('Error while decoding otpauth url.', error: e, stackTrace: stackTrace);
      setState(() {
        _currentOtp = '';
        _errorMessage = 'Error generating token $e';
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_timer == null) {
      _updateOtp();
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        _updateOtp();
      });
    }
  }

  @override
  void dispose() {
    super.dispose();
    _timer?.cancel();
    _timer = null;
  }

  @override
  Future<bool> copyValue() async {
    l.d('Copying OTP value.');
    final sm = ScaffoldMessenger.of(context);
    final str = S.of(context);
    final userNotified = await KeeClipboard.set(_currentOtp, true);
    if (!userNotified) {
      sm.showSnackBar(
        SnackBar(
          content: Row(mainAxisAlignment: MainAxisAlignment.center, children: [Text(str.detFieldCopied)]),
          duration: Duration(seconds: 3),
        ),
      );
    }
    return true;
  }

  @override
  Widget _buildEntryFieldEditor() => _errorMessage != null
      ? Text('$_errorMessage')
      : OtpFieldEntryEditor(period: _period, elapsed: _elapsed, otpCode: _currentOtp);

  @override
  Future<void> _handleMenuEntrySelected(BuildContext context, EntryAction entryAction) async {
    if (entryAction == EntryAction.copyRawData) {
      l.d('Copying raw OTP data.');
      final sm = ScaffoldMessenger.of(context);
      final str = S.of(context);
      final userNotified = await KeeClipboard.set(widget.field.textValue, true);
      if (!userNotified) {
        sm.showSnackBar(
          SnackBar(
            content: Row(mainAxisAlignment: MainAxisAlignment.center, children: [Text(str.detFieldCopied)]),
            duration: Duration(seconds: 3),
          ),
        );
      }
      return;
    }
    return super._handleMenuEntrySelected(context, entryAction);
  }

  @override
  List<FieldAction<EntryAction>> _buildFieldActions(BuildContext context) {
    final str = S.of(context);
    return super
        ._buildFieldActions(context)
        .where((action) => const [EntryAction.delete, EntryAction.copy].contains(action.value))
        // The OTP menu never had dividers.
        .map((action) => action.copyWith(dividerBefore: false))
        .followedBy([FieldAction(value: EntryAction.copyRawData, icon: Icons.code, label: str.copySecret)])
        .toList();
  }
}
