@TestOn('browser')
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/input/import_input.dart';
import 'package:keevault/import/input/text_decoding.dart';

import 'fixtures/import/fixtures.g.dart';

// The import parsers under Chrome (`flutter test --platform chrome [--wasm] test/import/browser_parsers_test.dart`). No dart:io here:
// the fixtures come from fixtures.g.dart, which tool/import_fixtures/generate_fixtures_dart.dart writes and
// fixtures_up_to_date_test.dart keeps in step with the files. The expected counts and titles are the ones the VM tests check.

/// One fixture file, the format that must parse it, and what the parse must produce.
class _Case {
  final String path;
  final ImportFormatId id;
  final int items;
  final String firstTitle;
  final String? password;

  const _Case(this.path, this.id, this.items, this.firstTitle, {this.password});

  String get name => path.split('/').last;
}

const _cases = <_Case>[
  _Case('generic_csv/basic.csv', ImportFormatId.csv, 4, 'Example Bank'),
  _Case('chrome/chrome_passwords.csv', ImportFormatId.chrome, 6, 'bank.example.com'),
  _Case('firefox/firefox_logins.csv', ImportFormatId.firefox, 4, 'bank.example.com'),
  _Case('apple/apple_passwords.csv', ImportFormatId.apple, 4, 'bank.example.com (alice@example.com)'),
  _Case('lastpass/lastpass_export.csv', ImportFormatId.lastpass, 8, 'Example Bank'),
  _Case('onepassword/1password8_export.csv', ImportFormatId.onepassword, 3, 'Example Bank'),
  _Case('bitwarden/bitwarden_export.json', ImportFormatId.bitwarden, 6, 'Example Bank'),
  _Case('bitwarden/bitwarden_export.csv', ImportFormatId.bitwarden, 3, 'Example Bank'),
  _Case(
    'bitwarden/bitwarden_encrypted_pbkdf2.json',
    ImportFormatId.bitwarden,
    6,
    'Example Bank',
    password: 'fixture-password',
  ),
  _Case('dashlane/legacy_export.json', ImportFormatId.dashlane, 3, 'Example Bank'),
];

Uint8List _bytes(String path) {
  final encoded = importFixturesBase64[path];
  if (encoded == null) throw StateError('no fixture $path in fixtures.g.dart');
  return base64Decode(encoded);
}

/// A zip built in memory from every fixture under [prefix] (a folder such as `dashlane/zip_contents/`), with the names inside
/// the zip relative to that folder, as they are in a real export.
Uint8List _zipOf(String prefix) {
  final archive = Archive();
  for (final entry in importFixturesBase64.entries) {
    if (!entry.key.startsWith(prefix)) continue;
    final bytes = base64Decode(entry.value);
    final name = entry.key.substring(prefix.length);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }
  if (archive.isEmpty) throw StateError('no fixtures under $prefix');
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

ImportFormat _format(ImportFormatId id) {
  final format = ImportFormats.byId(id);
  if (format == null) throw StateError('no registered format ${id.key}');
  return format;
}

void main() {
  for (final c in _cases) {
    test('${c.path} is detected as ${c.id.key} and parses to ${c.items} items', () async {
      final format = _format(c.id);
      final input = ImportInput(c.name, _bytes(c.path));
      expect(format.detect(input), ImportDetection.yes);
      final batch = await format.parse(input, password: c.password);
      expect(batch.items, hasLength(c.items));
      expect(batch.items.first.title, c.firstTitle);
    });
  }

  test('Dashlane zip built in memory from dashlane/zip_contents parses to 12 items', () async {
    final format = _format(ImportFormatId.dashlane);
    final input = ImportInput('dashlane-export.zip', _zipOf('dashlane/zip_contents/'));
    expect(format.detect(input), ImportDetection.yes);
    final batch = await format.parse(input);
    expect(batch.items, hasLength(12));
    expect(batch.items.first.title, 'Example Bank');
  });

  test('1PUX zip built in memory from onepassword/1pux_contents parses to 5 items with its attachment', () async {
    final format = _format(ImportFormatId.onepassword);
    final input = ImportInput('export.1pux', _zipOf('onepassword/1pux_contents/'));
    expect(format.detect(input), ImportDetection.yes);
    final batch = await format.parse(input);
    expect(batch.items, hasLength(5));
    expect(batch.items.first.title, 'Example Bank');
    expect(batch.items.last.title, 'Recovery codes');
  });

  test('windows1252_encoded.csv is not UTF-8, falls back to Windows-1252 and is marked lossy', () {
    final decoded = decodeImportText(_bytes('generic_csv/windows1252_encoded.csv'));
    expect(decoded.encoding, 'windows-1252');
    expect(decoded.lossy, isTrue);
    expect(decoded.text, contains('é'));
  });

  test('utf16le_tab_separated.txt decodes as UTF-16LE and parses as a tab separated CSV', () async {
    final bytes = _bytes('generic_csv/utf16le_tab_separated.txt');
    expect(decodeImportText(bytes).encoding, 'utf-16le');
    final batch = await _format(ImportFormatId.csv).parse(ImportInput('utf16le_tab_separated.txt', bytes));
    expect(batch.items, hasLength(1));
    expect(batch.items.first.title, 'Tab Site');
  });
}
