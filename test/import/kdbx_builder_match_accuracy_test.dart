import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/kdbx_builder.dart';

void main() {
  for (final accuracy in MatchAccuracy.values) {
    test('imported entries use the destination default match accuracy: ${accuracy.name}', () {
      final destination = KdbxFormat(
        null,
        null,
      ).create(Credentials(ProtectedValue.fromString('pw')), 'dest', header: KdbxHeader.createV3());
      destination.body.meta.browserSettings = BrowserDbSettings(defaultMatchAccuracy: accuracy);

      final batch = ImportBatch(ImportFormatId.csv)
        ..items.add(ImportedItem(title: 'Example', urls: ['https://www.example.com/login']));
      final built = ImportBatchToKdbx.build(
        batch,
        destinationMeta: destination.body.meta,
        sourceName: 'CSV',
        sourceTag: 'CSV',
      );

      final entry = built.file.body.rootGroup.entries.values.single;
      // Domain is the default, so it is not written and reads back as null.
      final matcher = entry.browserSettings.matcherConfigs.firstWhere((c) => c.matcherType == EntryMatcherType.Url);
      expect(matcher.urlMatchMethod ?? MatchAccuracy.Domain, accuracy);
    });
  }
}
