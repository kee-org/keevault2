import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/import/formats/generic_csv.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/input/import_input.dart';
import 'package:keevault/import/run_parse.dart';

/// A format whose parse throws what the test asks for. Defined at top level so it can be sent to an isolate.
class _ThrowingFormat extends ImportFormat {
  final Object Function() thrower;

  _ThrowingFormat(this.thrower);

  @override
  ImportFormatId get id => ImportFormatId.bitwarden;

  @override
  List<String> get fileExtensions => const ['json'];

  @override
  ImportDetection detect(ImportInput input) => ImportDetection.no;

  @override
  Future<ImportBatch> parse(ImportInput input, {String? password}) async {
    throw thrower();
  }
}

/// Holds something that cannot be sent to another isolate, so it only works when parsing stays on the main isolate.
class _MainIsolateOnlyFormat extends _ThrowingFormat {
  final ReceivePort port = ReceivePort();

  _MainIsolateOnlyFormat() : super(() => throw StateError('unused'));

  @override
  bool useIsolate(ImportInput input) => false;

  @override
  Future<ImportBatch> parse(ImportInput input, {String? password}) async => ImportBatch(ImportFormatId.bitwarden);
}

ImportInput _csv(String text) => ImportInput('test.csv', Uint8List.fromList(text.codeUnits));

void main() {
  test('returns the batch from the isolate', () async {
    final input = _csv('Title,UserName,Password,URL\nExample,alice,pw,https://example.com/\n');
    final batch = await runParse(GenericCsvFormat(), input);
    expect(batch.format, ImportFormatId.csv);
    expect(batch.items.map((i) => i.title), ['Example']);
    expect(batch.items.single.password, 'pw');
  });

  test('an ImportFormatException keeps its type, code and detail', () async {
    final input = _csv('Title,Password,URL\nx,y,z\n');
    await expectLater(
      runParse(GenericCsvFormat(), input),
      throwsA(
        isA<ImportFormatException>()
            .having((e) => e.code, 'code', ImportErrorCodes.missingColumns)
            .having((e) => e.detail, 'detail', contains('UserName')),
      ),
    );
  });

  test('ImportPasswordRequired and ImportWrongPassword arrive as themselves', () async {
    final input = _csv('{}');
    await expectLater(
      runParse(_ThrowingFormat(() => const ImportPasswordRequired()), input),
      throwsA(isA<ImportPasswordRequired>()),
    );
    await expectLater(
      runParse(_ThrowingFormat(() => const ImportWrongPassword()), input, password: 'nope'),
      throwsA(isA<ImportWrongPassword>()),
    );
  });

  test('an Error inside the parser becomes a plain Exception, not a RemoteError', () async {
    final input = _csv('{}');
    await expectLater(
      runParse(_ThrowingFormat(() => StateError('bug')), input),
      throwsA(isA<Exception>().having((e) => e.toString(), 'message', isNot(contains('bug')))),
    );
  });

  test('a format that opts out of isolates is parsed on the main isolate', () async {
    final format = _MainIsolateOnlyFormat();
    addTearDown(format.port.close);
    final batch = await runParse(format, _csv('{}'));
    expect(batch.format, ImportFormatId.bitwarden);
  });
}
