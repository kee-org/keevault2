import 'package:keevault/generated/l10n.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/dialog_utils.dart';

/// The first-time explanation, shown when the window is shown again after it was hidden (plan D11). Returns true when the
/// user ticked "don't show again".
Future<bool> showTrayHideNotice(BuildContext context) async {
  final str = S.of(context);
  var dontShowAgain = false;
  final result = await showDialog<bool>(
    context: context,
    routeSettings: const RouteSettings(name: '/dialog/alert/tray_hide_notice'),
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        scrollable: true,
        title: Text(str.sshAgentTrayHiddenTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(str.sshAgentTrayHiddenBody),
            const SizedBox(height: 8),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(str.sshAgentTrayDontShowAgain),
              value: dontShowAgain,
              onChanged: (value) => setState(() => dontShowAgain = value ?? false),
            ),
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(str.alertOk))],
      ),
    ),
  );
  return result == true && dontShowAgain;
}

/// Tells the user that closing or locking could not save, so the window stayed open.
Future<void> showTrayNotSaved(BuildContext context) async {
  final str = S.of(context);
  await DialogUtils.showSimpleAlertDialog(context, null, str.sshAgentTrayNotSaved, routeAppend: 'tray_not_saved');
}
