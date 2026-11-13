import 'package:keevault/cubit/import_cubit.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/widgets/import/import_sources.dart';
import 'package:material_ui/material_ui.dart';

/// How many entry titles the preview lists.
const int _previewTitleLimit = 20;

/// What a parsed file contains, before anything is imported: counts, groups, skipped items and warnings, and the first
/// titles. It never shows a password, user name, note, URL or other field value.
class ImportPreview extends StatelessWidget {
  final ImportPreviewReady state;

  const ImportPreview({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    final batch = state.batch;
    final items = batch.items;
    final titleStyle = theme.textTheme.titleSmall;
    final shownTitles = items.take(_previewTitleLimit).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8.0),
            child: Text(str.importNothingToImport, style: theme.textTheme.headlineSmall),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8.0),
            child: Text(
              str.importPreviewSummary(items.length, _groupCount(items)),
              style: theme.textTheme.headlineSmall,
            ),
          ),
          Wrap(
            spacing: 8.0,
            runSpacing: 8.0,
            children: [
              for (final entry in _kindCounts(items).entries)
                Chip(label: Text(_kindLabel(str, entry.key, entry.value))),
            ],
          ),
        ],
        if (batch.skippedCount > 0) ...[
          Padding(
            padding: const EdgeInsets.only(top: 16.0, bottom: 4.0),
            child: Text(str.importSkippedSummary(batch.skippedCount), style: titleStyle),
          ),
          for (final entry in batch.skippedReasons.entries)
            Text('${importIssueMessage(str, ImportIssue(entry.key))} (${entry.value})'),
        ],
        if (batch.issues.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: 16.0, bottom: 4.0),
            child: Text(str.importWarnings, style: titleStyle),
          ),
          for (final group in _issuesByCode(batch.issues).entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 4.0),
              child: Text(
                group.value.length > 1
                    ? '${importIssueMessage(str, group.value.first)} (${group.value.length})'
                    : importIssueMessage(str, group.value.first),
              ),
            ),
        ],
        if (shownTitles.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: 16.0, bottom: 4.0),
            child: Text(str.importFirstTitles(shownTitles.length), style: titleStyle),
          ),
          for (final item in shownTitles)
            Padding(
              padding: const EdgeInsets.only(bottom: 2.0),
              child: Text(item.title.trim().isEmpty ? '(untitled)' : item.title),
            ),
        ],
      ],
    );
  }
}

/// The number of distinct non-empty group paths. Items at the top of the import group are not counted.
int _groupCount(List<ImportedItem> items) {
  final paths = <String>{};
  for (final item in items) {
    final path = item.groupPath.where((g) => g.isNotEmpty).join('\u001f');
    if (path.isNotEmpty) paths.add(path);
  }
  return paths.length;
}

/// The count of each kind that is present, in the order of [ImportItemKind].
Map<ImportItemKind, int> _kindCounts(List<ImportedItem> items) {
  final counts = <ImportItemKind, int>{};
  for (final item in items) {
    counts[item.kind] = (counts[item.kind] ?? 0) + 1;
  }
  return {
    for (final kind in ImportItemKind.values)
      if (counts.containsKey(kind)) kind: counts[kind]!,
  };
}

String _kindLabel(S s, ImportItemKind kind, int count) {
  return switch (kind) {
    ImportItemKind.login => s.importKindLogin(count),
    ImportItemKind.note => s.importKindNote(count),
    ImportItemKind.card => s.importKindCard(count),
    ImportItemKind.identity => s.importKindIdentity(count),
    ImportItemKind.bankAccount => s.importKindBankAccount(count),
    ImportItemKind.document => s.importKindDocument(count),
    ImportItemKind.sshKey => s.importKindSshKey(count),
    ImportItemKind.wifi => s.importKindWifi(count),
    ImportItemKind.other => s.importKindOther(count),
  };
}

/// Issues grouped by code, in the order each code first appears.
Map<String, List<ImportIssue>> _issuesByCode(List<ImportIssue> issues) {
  final groups = <String, List<ImportIssue>>{};
  for (final issue in issues) {
    groups.putIfAbsent(issue.code, () => []).add(issue);
  }
  return groups;
}
