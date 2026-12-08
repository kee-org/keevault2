import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../developer_mode.dart';
import '../entry_xml.dart';
import '../generated/l10n.dart';
import '../kee_clipboard.dart';

/// Extra entry details that are only shown in developer mode: the entry's UUID and a button that copies its XML.
class EntryDeveloperInfo extends StatelessWidget {
  const EntryDeveloperInfo({super.key, required this.uuid, required this.findEntry});

  final KdbxUuid uuid;

  /// The entry in the vault, looked up only when it is needed
  final KdbxEntry? Function() findEntry;

  Future<void> _copyXml(BuildContext context) async {
    final entry = findEntry();
    if (entry == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final str = S.of(context);
    // Includes passwords, so it gets the same clipboard protection as they do
    final userNotified = await KeeClipboard.set(entryToXmlString(entry), true);
    if (!userNotified) {
      messenger.showSnackBar(SnackBar(content: Text(str.entryCopied), duration: const Duration(seconds: 2)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: DeveloperMode.enabled,
      builder: (context, enabled, _) {
        if (!enabled) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Padding(padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 8.0), child: Text(str.detUuid)),
                Flexible(child: SelectableText(uuid.toString())),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 8.0),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.content_copy),
                label: Text(str.copyXml),
                onPressed: () async => await _copyXml(context),
              ),
            ),
          ],
        );
      },
    );
  }
}
