import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/cubit/import_cubit.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/input/import_input.dart';

class _PasskeyFormat extends ImportFormat {
  @override
  ImportFormatId get id => ImportFormatId.bitwarden;

  @override
  List<String> get fileExtensions => const ['json'];

  @override
  ImportDetection detect(ImportInput input) => ImportDetection.yes;

  @override
  Future<ImportBatch> parse(ImportInput input, {String? password}) async {
    ImportedPasskey passkey(String id) =>
        ImportedPasskey(credentialId: id, privateKeyPem: 'pem', relyingParty: 'example.com');
    return ImportBatch(
      ImportFormatId.bitwarden,
      items: [
        ImportedItem(title: 'One', passkeys: [passkey('a')], sourceId: 'item 1'),
        ImportedItem(title: 'Two', passkeys: [passkey('b'), passkey('c')], sourceId: 'item 2'),
        ImportedItem(title: 'Three', sourceId: 'item 3'),
      ],
    );
  }
}

void main() {
  test('the preview reports one passkeyKept issue per kept passkey, whatever the source', () async {
    final cubit = ImportCubit(ImportFormatId.bitwarden, formats: [_PasskeyFormat()]);
    addTearDown(cubit.close);

    await cubit.loadInput(ImportInput('x.json', Uint8List.fromList('{}'.codeUnits)));

    final state = cubit.state as ImportPreviewReady;
    final kept = state.batch.issues.where((i) => i.code == ImportIssueCodes.passkeyKept).map((i) => i.detail).toList();
    expect(kept, ['item 1', 'item 2', 'item 2']);
  });
}
