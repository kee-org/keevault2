import 'package:keevault/import/formats/apple_passwords_csv.dart';
import 'package:keevault/import/formats/bitwarden.dart';
import 'package:keevault/import/formats/chrome_csv.dart';
import 'package:keevault/import/formats/dashlane.dart';
import 'package:keevault/import/formats/firefox_csv.dart';
import 'package:keevault/import/formats/generic_csv.dart';
import 'package:keevault/import/formats/lastpass_csv.dart';
import 'package:keevault/import/formats/onepassword.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/input/import_input.dart';

/// How well a file matches a format.
enum ImportDetection { no, maybe, yes }

/// One source format. Parsers return plain data (see [ImportBatch]) and know nothing about KDBX.
abstract class ImportFormat {
  ImportFormatId get id;

  /// Advisory only. Pickers on Android and iOS ignore it; it is shown in instructions.
  List<String> get fileExtensions;

  /// Header or structure based, and cheap.
  ImportDetection detect(ImportInput input);

  /// True when the file is encrypted and needs a password. Bitwarden password-protected exports only, for now.
  bool needsPassword(ImportInput input) => false;

  /// False when parse() calls code that must run on the main isolate (for example, Argon2 through its FFI wrapper).
  bool useIsolate(ImportInput input) => true;

  Future<ImportBatch> parse(ImportInput input, {String? password});
}

/// The registered formats.
abstract final class ImportFormats {
  /// Registered in display order: csv, 1password, bitwarden, dashlane, lastpass, chrome, firefox, apple
  static final List<ImportFormat> all = _registered();

  static List<ImportFormat> _registered() => [
    GenericCsvFormat(),
    OnePasswordFormat(),
    BitwardenFormat(),
    DashlaneFormat(),
    LastPassCsvFormat(),
    ChromeCsvFormat(),
    FirefoxCsvFormat(),
    ApplePasswordsCsvFormat(),
  ];

  static ImportFormat? byId(ImportFormatId id) {
    for (final format in all) {
      if (format.id == id) return format;
    }
    return null;
  }
}
