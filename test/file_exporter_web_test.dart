@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/files/file_exporter_web.dart';
import 'package:web/web.dart' as web;

// Runs under both dart2js and dart2wasm: `flutter test --platform chrome [--wasm] test/file_exporter_web_test.dart`
void main() {
  test('web export is a download of a blob that contains exactly the bytes', () async {
    String? downloadedUrl;
    String? downloadedName;
    final exporter = WebFileExporter(
      clickDownload: (url, name) {
        downloadedUrl = url;
        downloadedName = name;
      },
    );
    expect(exporter.isDownload, isTrue);
    final data = Uint8List.fromList(List.generate(1000, (i) => i % 256));
    final result = await exporter.saveFile(fileName: 'vault.kdbx', data: data, mimeType: 'application/octet-stream');
    expect(result, 'vault.kdbx');
    expect(downloadedName, 'vault.kdbx');
    expect(downloadedUrl, startsWith('blob:'));

    final response = await web.window.fetch(downloadedUrl!.toJS).toDart;
    final buffer = (await response.arrayBuffer().toDart).toDart;
    expect(buffer.asUint8List(), data);
  });
}
