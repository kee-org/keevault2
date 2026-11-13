import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';

const int _bom = 0xFEFF;
const int _cr = 0x0D;
const int _lf = 0x0A;
const int _quote = 0x22;
const int _comma = 0x2C;
const int _semicolon = 0x3B;
const int _tab = 0x09;

/// The delimiters tried by sniffing, in priority order.
const List<int> _sniffCandidates = [_comma, _semicolon, _tab];

/// One data row. [values] always has exactly as many entries as the table has headers.
class CsvRow {
  /// 1-based line number in the file where the row starts. The header is usually row 1.
  final int number;

  /// Padded with '' or truncated to the header count. Not trimmed.
  final List<String> values;

  const CsvRow(this.number, this.values);

  /// True when every value is empty after trimming.
  bool get isEmpty {
    for (final value in values) {
      if (value.trim().isNotEmpty) return false;
    }
    return true;
  }
}

/// A parsed CSV file: trimmed headers, rows and the structural issues found while reading.
class CsvTable {
  final String delimiter;

  /// Trimmed. A duplicate (case-insensitive) name gets ' (2)', ' (3)' ... and keeps its original case.
  final List<String> headers;

  /// Zero-length lines are dropped. Rows whose values are all empty are kept (see [CsvRow.isEmpty]).
  final List<CsvRow> rows;

  /// rowTooShort and rowTooLong issues, with the row number.
  final List<ImportIssue> issues;

  final Map<String, int> _index;

  CsvTable(this.delimiter, this.headers, this.rows, this.issues) : _index = _buildIndex(headers);

  static Map<String, int> _buildIndex(List<String> headers) {
    final index = <String, int>{};
    for (var i = 0; i < headers.length; i++) {
      index.putIfAbsent(_key(headers[i]), () => i);
    }
    return index;
  }

  /// The column index of [name], or of the first matching alias. Case-insensitive, ignores surrounding spaces and a
  /// leading BOM. The first match wins.
  int? indexOf(String name, {List<String> aliases = const []}) {
    final direct = _index[_key(name)];
    if (direct != null) return direct;
    for (final alias in aliases) {
      final found = _index[_key(alias)];
      if (found != null) return found;
    }
    return null;
  }

  bool hasColumn(String name, {List<String> aliases = const []}) => indexOf(name, aliases: aliases) != null;

  /// The value in [row] for the column, as in the file (not trimmed). Null when the column is absent.
  String? value(CsvRow row, String name, {List<String> aliases = const []}) {
    final i = indexOf(name, aliases: aliases);
    return i == null ? null : row.values[i];
  }

  /// The trimmed value, or null when the column is absent or the value is empty.
  String? text(CsvRow row, String name, {List<String> aliases = const []}) {
    final raw = value(row, name, aliases: aliases);
    if (raw == null) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

/// Parses RFC 4180 CSV text.
///
/// Quoted fields may hold delimiters, `""` escapes and line breaks. CR, LF and CRLF all end a line. A leading BOM is
/// removed. When [delimiter] is null it is sniffed from the header line: the first of `,` `;` tab that appears outside
/// quotes wins, and ',' is the default. Empty or whitespace-only input gives a table with no headers and no rows.
///
/// Throws [ImportFormatException] with [ImportErrorCodes.unterminatedQuote] (detail: the row where the quoted field
/// started) when a quoted field is still open at the end of the input.
CsvTable readCsv(String text, {String? delimiter}) {
  if (delimiter != null && delimiter.length != 1) {
    throw ArgumentError.value(delimiter, 'delimiter', 'must be a single character');
  }
  var source = text;
  if (source.isNotEmpty && source.codeUnitAt(0) == _bom) {
    source = source.substring(1);
  }
  if (source.trim().isEmpty) {
    return CsvTable(delimiter ?? ',', const [], const [], const []);
  }
  final delimiterUnit = delimiter == null ? _sniffDelimiter(source) : delimiter.codeUnitAt(0);
  final scanner = _CsvScanner(source, delimiterUnit);

  final headers = <String>[];
  if (scanner.next()) {
    final used = <String>{};
    for (final raw in scanner.fields) {
      var name = raw.trim();
      if (used.contains(_key(name))) {
        var n = 2;
        var candidate = '$name ($n)'.trim();
        while (used.contains(_key(candidate))) {
          n++;
          candidate = '$name ($n)'.trim();
        }
        name = candidate;
      }
      used.add(_key(name));
      headers.add(name);
    }
  }

  final width = headers.length;
  final rows = <CsvRow>[];
  final issues = <ImportIssue>[];
  while (scanner.next()) {
    final raw = scanner.fields;
    final values = _fit(raw, width);
    if (raw.length != width) {
      // Only report rows that carry any data, so that rows of separators alone stay silent.
      var hasData = false;
      for (final value in raw) {
        if (value.trim().isNotEmpty) {
          hasData = true;
          break;
        }
      }
      if (hasData) {
        issues.add(
          ImportIssue(
            raw.length < width ? ImportIssueCodes.rowTooShort : ImportIssueCodes.rowTooLong,
            row: scanner.number,
          ),
        );
      }
    }
    rows.add(CsvRow(scanner.number, values));
  }

  return CsvTable(String.fromCharCode(delimiterUnit), headers, rows, issues);
}

/// Pads with '' or truncates [raw] to [width]. Returns [raw] itself when the length already matches.
List<String> _fit(List<String> raw, int width) {
  if (raw.length == width) return raw;
  if (raw.length > width) return raw.sublist(0, width);
  return [...raw, ...List<String>.filled(width - raw.length, '')];
}

/// Lookup key: no leading BOM, trimmed, lower case.
String _key(String name) {
  var s = name;
  if (s.isNotEmpty && s.codeUnitAt(0) == _bom) {
    s = s.substring(1);
  }
  return s.trim().toLowerCase();
}

/// Looks at the first record only. Delimiters inside quotes do not count.
int _sniffDelimiter(String source) {
  final counts = List<int>.filled(_sniffCandidates.length, 0);
  final n = source.length;
  var i = 0;
  var inQuote = false;
  var atFieldStart = true;
  while (i < n) {
    final c = source.codeUnitAt(i);
    if (inQuote) {
      if (c == _quote) {
        if (i + 1 < n && source.codeUnitAt(i + 1) == _quote) {
          i += 2;
          continue;
        }
        inQuote = false;
      }
      i++;
      continue;
    }
    if (c == _cr || c == _lf) break;
    if (c == _quote && atFieldStart) {
      inQuote = true;
      atFieldStart = false;
    } else {
      final k = _sniffCandidates.indexOf(c);
      if (k >= 0) {
        counts[k]++;
        atFieldStart = true;
      } else {
        atFieldStart = false;
      }
    }
    i++;
  }
  for (var k = 0; k < counts.length; k++) {
    if (counts[k] > 0) return _sniffCandidates[k];
  }
  return _comma;
}

/// Reads one record at a time. Zero-length lines are skipped and do not produce a record.
class _CsvScanner {
  _CsvScanner(this._text, this._delimiter) : _n = _text.length;

  final String _text;
  final int _delimiter;
  final int _n;
  int _pos = 0;
  int _line = 1;

  /// Physical line where the current record starts.
  int number = 0;

  /// Raw field values of the current record, quotes removed.
  List<String> fields = const [];

  bool next() {
    while (_pos < _n) {
      final c = _text.codeUnitAt(_pos);
      if (c == _lf) {
        _pos++;
        _line++;
      } else if (c == _cr) {
        _pos++;
        if (_pos < _n && _text.codeUnitAt(_pos) == _lf) _pos++;
        _line++;
      } else {
        break;
      }
    }
    if (_pos >= _n) return false;

    number = _line;
    final out = <String>[];
    final buf = StringBuffer();
    while (true) {
      if (_pos < _n && _text.codeUnitAt(_pos) == _quote) {
        final quoteLine = _line;
        _pos++;
        buf.clear();
        while (true) {
          if (_pos >= _n) {
            throw ImportFormatException(ImportErrorCodes.unterminatedQuote, detail: '$quoteLine');
          }
          final c = _text.codeUnitAt(_pos);
          if (c == _quote) {
            if (_pos + 1 < _n && _text.codeUnitAt(_pos + 1) == _quote) {
              buf.writeCharCode(_quote);
              _pos += 2;
              continue;
            }
            _pos++;
            break;
          }
          if (c == _cr) {
            buf.writeCharCode(_cr);
            _pos++;
            if (_pos < _n && _text.codeUnitAt(_pos) == _lf) {
              buf.writeCharCode(_lf);
              _pos++;
            }
            _line++;
            continue;
          }
          if (c == _lf) {
            buf.writeCharCode(_lf);
            _pos++;
            _line++;
            continue;
          }
          buf.writeCharCode(c);
          _pos++;
        }
        // Anything between the closing quote and the next delimiter is kept (lenient, as spreadsheets do).
        while (_pos < _n) {
          final c = _text.codeUnitAt(_pos);
          if (c == _delimiter || c == _cr || c == _lf) break;
          buf.writeCharCode(c);
          _pos++;
        }
        out.add(buf.toString());
      } else {
        final start = _pos;
        while (_pos < _n) {
          final c = _text.codeUnitAt(_pos);
          if (c == _delimiter || c == _cr || c == _lf) break;
          _pos++;
        }
        out.add(_text.substring(start, _pos));
      }

      if (_pos >= _n) break;
      final c = _text.codeUnitAt(_pos);
      if (c == _delimiter) {
        _pos++;
        continue;
      }
      if (c == _cr) {
        _pos++;
        if (_pos < _n && _text.codeUnitAt(_pos) == _lf) _pos++;
      } else {
        _pos++;
      }
      _line++;
      break;
    }
    fields = out;
    return true;
  }
}
