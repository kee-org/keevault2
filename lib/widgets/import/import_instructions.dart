import 'package:keevault/generated/l10n.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:material_ui/material_ui.dart';

/// The instructions at the top of a format's import screen: how to export from the other app, or for CSV the layout
/// of the file
class ImportInstructions extends StatelessWidget {
  final ImportFormatId format;

  const ImportInstructions({super.key, required this.format});

  @override
  Widget build(BuildContext context) {
    if (format == ImportFormatId.csv) return const _CsvInstructions();
    final steps = _steps(S.of(context), format);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8.0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 28, child: Text('${i + 1}.')),
                Expanded(child: Text(steps[i])),
              ],
            ),
          ),
      ],
    );
  }
}

List<String> _steps(S s, ImportFormatId id) {
  return switch (id) {
    ImportFormatId.csv => const [],
    ImportFormatId.lastpass => [
      s.importLastPassInstructions1,
      s.importLastPassInstructions2,
      s.importLastPassInstructions3,
      s.importLastPassInstructions4,
    ],
    ImportFormatId.onepassword => [
      s.import1PasswordInstructions1,
      s.import1PasswordInstructions2,
      s.import1PasswordInstructions3,
      s.import1PasswordInstructions4,
    ],
    ImportFormatId.bitwarden => [
      s.importBitwardenInstructions1,
      s.importBitwardenInstructions2,
      s.importBitwardenInstructions3,
      s.importBitwardenInstructions4,
      s.importBitwardenInstructions5,
    ],
    ImportFormatId.dashlane => [
      s.importDashlaneInstructions1,
      s.importDashlaneInstructions2,
      s.importDashlaneInstructions3,
      s.importDashlaneInstructions4,
    ],
    ImportFormatId.chrome => [
      s.importChromeInstructions1,
      s.importChromeInstructions2,
      s.importChromeInstructions3,
      s.importChromeInstructions4,
    ],
    ImportFormatId.firefox => [
      s.importFirefoxInstructions1,
      s.importFirefoxInstructions2,
      s.importFirefoxInstructions3,
      s.importFirefoxInstructions4,
    ],
    ImportFormatId.apple => [
      s.importAppleInstructions1,
      s.importAppleInstructions2,
      s.importAppleInstructions3,
      s.importAppleInstructions4,
    ],
  };
}

/// The header and one row of a CSV file, as an example. The row is taken from
/// test/fixtures/import/generic_csv/kv1_column_order.csv.
const _csvExample =
    'UserName,Password,URL,Title,Notes\n'
    'carol,s3cret!,https://forum.example.com/,Example Forum,Signed up in 2019';

class _CsvInstructions extends StatelessWidget {
  const _CsvInstructions();

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    final rules = str.importCsvRules.split('\n');
    final headerStyle = theme.textTheme.titleSmall;
    final cellStyle = theme.textTheme.bodyMedium;

    Widget cell(String text, {bool header = false}) => Padding(
      padding: const EdgeInsets.all(8.0),
      child: Text(text, style: header ? headerStyle : cellStyle),
    );

    final columns = <(String, bool, String, String)>[
      ('Title', true, str.importCsvDescTitle, ''),
      ('UserName', true, str.importCsvDescUserName, 'User Name'),
      ('Password', true, str.importCsvDescPassword, ''),
      ('URL', true, str.importCsvDescUrl, ''),
      ('Notes', false, str.importCsvDescNotes, ''),
      ('Group', false, str.importCsvDescGroup, ''),
      ('Tags', false, str.importCsvDescTags, ''),
      ('Any other column', false, str.importCsvDescOther, ''),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(padding: const EdgeInsets.only(bottom: 12.0), child: Text(str.importCsvColumnsIntro)),
        Table(
          border: TableBorder.all(color: theme.dividerColor),
          columnWidths: const {
            0: IntrinsicColumnWidth(),
            1: IntrinsicColumnWidth(),
            2: FlexColumnWidth(2),
            3: FlexColumnWidth(1.5),
          },
          defaultVerticalAlignment: TableCellVerticalAlignment.top,
          children: [
            TableRow(
              children: [
                cell(str.importCsvTableColumn, header: true),
                cell(str.importCsvTableRequired, header: true),
                cell(str.importCsvTableBecomes, header: true),
                cell(str.importCsvTableAlternatives, header: true),
              ],
            ),
            for (final (name, required, becomes, alternatives) in columns)
              TableRow(
                children: [
                  cell(name),
                  cell(required ? str.importCsvYes : str.importCsvNo),
                  cell(becomes),
                  cell(alternatives),
                ],
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 16.0, bottom: 4.0),
          child: Text(str.importCsvExampleTitle, style: headerStyle),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Container(
            padding: const EdgeInsets.all(12.0),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8.0),
            ),
            child: Text(_csvExample, style: cellStyle?.copyWith(fontFamily: 'monospace')),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 16.0, bottom: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final rule in rules)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6.0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(width: 20, child: Text('•')),
                      Expanded(child: Text(rule)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        Text(str.importCsvSpreadsheetTip),
      ],
    );
  }
}
