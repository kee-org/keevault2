/// Removes characters that XML 1.0 forbids: control characters other than tab, LF and CR, U+FFFE, U+FFFF and
/// lone surrogates. Valid surrogate pairs (characters above U+FFFF, such as emoji) are kept.
String stripForbiddenXmlChars(String s) {
  var needsChange = false;
  for (var i = 0; i < s.length && !needsChange; i++) {
    final c = s.codeUnitAt(i);
    if (_isHighSurrogate(c)) {
      if (i + 1 < s.length && _isLowSurrogate(s.codeUnitAt(i + 1))) {
        i++;
      } else {
        needsChange = true;
      }
    } else if (_isLowSurrogate(c) || !_isXmlChar(c)) {
      needsChange = true;
    }
  }
  if (!needsChange) return s;

  final out = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    if (_isHighSurrogate(c)) {
      if (i + 1 < s.length && _isLowSurrogate(s.codeUnitAt(i + 1))) {
        out.write(s.substring(i, i + 2));
        i++;
      }
    } else if (!_isLowSurrogate(c) && _isXmlChar(c)) {
      out.writeCharCode(c);
    }
  }
  return out.toString();
}

/// Turns CRLF and lone CR into LF.
String normaliseLineEndings(String s) => s.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

final _htmlEntityPattern = RegExp(r'&(#[xX][0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);');

const _namedHtmlEntities = {'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'"};

/// Decodes `&amp;` `&lt;` `&gt;` `&quot;` `&apos;` and numeric references (`&#39;`, `&#x27;`) in one pass, so
/// `&amp;lt;` becomes `&lt;`. Unknown or invalid references are left as they are.
String decodeHtmlEntities(String s) {
  if (!s.contains('&')) return s;
  return s.replaceAllMapped(_htmlEntityPattern, (m) {
    final body = m.group(1)!;
    if (body.startsWith('#')) {
      final isHex = body.length > 1 && (body[1] == 'x' || body[1] == 'X');
      final code = isHex ? int.tryParse(body.substring(2), radix: 16) : int.tryParse(body.substring(1));
      if (code == null || code > 0x10FFFF || (code >= 0xD800 && code <= 0xDFFF)) return m.group(0)!;
      return String.fromCharCodes([code]);
    }
    return _namedHtmlEntities[body] ?? m.group(0)!;
  });
}

/// True when [decodeHtmlEntities] would change [s].
bool hasHtmlEntities(String s) => decodeHtmlEntities(s) != s;

/// A UTF-16 code unit that is allowed in XML 1.0 outside surrogates (surrogates are checked separately).
bool _isXmlChar(int c) =>
    c == 0x9 || c == 0xA || c == 0xD || (c >= 0x20 && c <= 0xD7FF) || (c >= 0xE000 && c <= 0xFFFD);

bool _isHighSurrogate(int c) => c >= 0xD800 && c <= 0xDBFF;

bool _isLowSurrogate(int c) => c >= 0xDC00 && c <= 0xDFFF;
