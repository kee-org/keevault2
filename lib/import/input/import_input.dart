import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/input/text_decoding.dart';

/// Largest file accepted for import.
const int maxImportInputBytes = 100 * 1024 * 1024;

/// Largest total uncompressed size accepted for the files inside a zip.
const int maxZipExpandedBytes = 200 * 1024 * 1024;

/// The bytes of a file picked for import, with lazily decoded text and zip contents.
///
/// The constructor does not throw. Call [checkLimits] before parsing.
class ImportInput {
  final String name;
  final Uint8List bytes;

  DecodedText? _decoded;
  bool _zipTried = false;
  Archive? _zip;

  ImportInput(this.name, this.bytes);

  /// Lower case extension without the dot, or '' when there is none.
  String get extension {
    final slash = name.lastIndexOf('/');
    final backslash = name.lastIndexOf('\\');
    final base = name.substring((slash > backslash ? slash : backslash) + 1);
    final dot = base.lastIndexOf('.');
    if (dot < 0 || dot == base.length - 1) return '';
    return base.substring(dot + 1).toLowerCase();
  }

  DecodedText get decoded => _decoded ??= decodeImportText(bytes);

  String get text => decoded.text;

  bool get isZip => bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4B && bytes[2] == 0x03 && bytes[3] == 0x04;

  /// The zip contents, or null when the file is not a zip or cannot be read.
  Archive? get zip {
    if (!_zipTried) {
      _zipTried = true;
      if (isZip) {
        try {
          _zip = ZipDecoder().decodeBytes(bytes);
        } catch (_) {
          _zip = null;
        }
      }
    }
    return _zip;
  }

  /// True when the first bytes contain a NUL and the file is not UTF-16 (which has NULs in ASCII text).
  bool get looksBinary {
    if (bytes.length >= 2 && ((bytes[0] == 0xFF && bytes[1] == 0xFE) || (bytes[0] == 0xFE && bytes[1] == 0xFF))) {
      return false;
    }
    final end = bytes.length < 8192 ? bytes.length : 8192;
    for (var i = 0; i < end; i++) {
      if (bytes[i] == 0) return true;
    }
    return false;
  }

  /// Throws [ImportFormatException] with [ImportErrorCodes.tooLarge] when the file, or the expanded size of a zip,
  /// is over its limit. The limits can be lowered in tests.
  void checkLimits({int maxBytes = maxImportInputBytes, int maxExpandedBytes = maxZipExpandedBytes}) {
    if (bytes.length > maxBytes) {
      throw const ImportFormatException(ImportErrorCodes.tooLarge);
    }
    final archive = zip;
    if (archive == null) return;
    var expanded = 0;
    for (final file in archive) {
      if (!file.isFile) continue;
      expanded += file.size;
      if (expanded > maxExpandedBytes) {
        throw const ImportFormatException(ImportErrorCodes.tooLarge);
      }
    }
  }
}
