import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../cubit/entry_cubit.dart';
import '../../generated/l10n.dart';
import '../../kee_clipboard.dart';
import '../dialog_utils.dart';
import 'entry_selection.dart';
import 'entry_values.dart';

/// Copying and opening values of an entry, from the context menu, the toolbar and the keyboard shortcuts.
class EntryActions {
  static Future<void> copyUsername(BuildContext context, EntryValues values) =>
      _copy(context, values.username, sensitive: false);

  static Future<void> copyPassword(BuildContext context, EntryValues values) =>
      _copy(context, values.password, sensitive: true);

  static Future<void> copyUrl(BuildContext context, EntryValues values) => _copy(context, values.url, sensitive: false);

  static Future<void> copyTotp(BuildContext context, EntryValues values) =>
      _copy(context, values.totpCode() ?? '', sensitive: true);

  static Future<void> openUrl(BuildContext context, EntryValues values) async {
    final uri = values.launchableUri;
    if (uri == null) {
      _say(context, S.of(context).nothingToCopy);
      return;
    }
    await DialogUtils.openUrl(uri.toString());
  }

  static Future<void> _copy(BuildContext context, String text, {required bool sensitive}) async {
    final messenger = ScaffoldMessenger.of(context);
    final str = S.of(context);
    if (text.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(str.nothingToCopy), duration: const Duration(seconds: 2)));
      return;
    }
    final osNotified = await KeeClipboard.set(text, sensitive);
    if (!osNotified) {
      messenger.showSnackBar(SnackBar(content: Text(str.entryCopied), duration: const Duration(seconds: 2)));
    }
  }

  static void _say(BuildContext context, String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 2)));

  /// The right-click menu of an entry in the list
  static Future<void> showContextMenu(BuildContext context, KdbxEntry entry, Offset globalPosition) async {
    final str = S.of(context);
    final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final selection = EntrySelection(context);
    final values = EntryValues.fromKdbx(entry);
    final choice = await showMenu<_MenuChoice>(
      context: context,
      position: RelativeRect.fromRect(globalPosition & const Size(1, 1), Offset.zero & overlay.size),
      items: [
        PopupMenuItem(value: _MenuChoice.copyUsername, child: Text(str.copyUsername)),
        PopupMenuItem(value: _MenuChoice.copyPassword, child: Text(str.copyPassword)),
        PopupMenuItem(value: _MenuChoice.copyUrl, enabled: values.url.isNotEmpty, child: Text(str.copyUrl)),
        if (values.totpUri != null) PopupMenuItem(value: _MenuChoice.copyTotp, child: Text(str.copyTotp)),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: _MenuChoice.openUrl,
          enabled: values.launchableUri != null,
          child: Text(str.openInBrowser),
        ),
        PopupMenuItem(value: _MenuChoice.edit, child: Text(str.editEntry)),
        PopupMenuItem(value: _MenuChoice.delete, child: Text(str.delete)),
      ],
    );
    if (choice == null || !context.mounted) return;
    switch (choice) {
      case _MenuChoice.copyUsername:
        await copyUsername(context, values);
      case _MenuChoice.copyPassword:
        await copyPassword(context, values);
      case _MenuChoice.copyUrl:
        await copyUrl(context, values);
      case _MenuChoice.copyTotp:
        await copyTotp(context, values);
      case _MenuChoice.openUrl:
        await openUrl(context, values);
      case _MenuChoice.edit:
        await selection.select(entry);
      case _MenuChoice.delete:
        await selection.delete(entry);
    }
  }

  /// Values of what is shown in the detail pane (including unsaved changes), or null if nothing is
  static EntryValues? openEntryValues(BuildContext context) {
    final state = BlocProvider.of<EntryCubit>(context).state;
    return state is EntryLoaded ? EntryValues.fromViewModel(state.entry) : null;
  }
}

enum _MenuChoice { copyUsername, copyPassword, copyUrl, copyTotp, openUrl, edit, delete }
