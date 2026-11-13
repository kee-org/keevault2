/// Internationalised domain name helpers for the KeePassRPC URL matcher.
///
/// Mirrors what .NET's `IdnMapping` does in `DomainPublicSuffix.DomainName` (`ParseDomainName`): labels that start with
/// `xn--` are decoded to Unicode, and non-ASCII labels are encoded to `xn--` punycode. Only lower-casing is applied
/// before encoding. Full IDNA (nameprep, NFKC normalisation and the `IdnMapping` validation rules) is not implemented,
/// so exotic input can differ from .NET. Punycode is RFC 3492.
class Idn {
  const Idn._();

  static const int _base = 36;
  static const int _tMin = 1;
  static const int _tMax = 26;
  static const int _skew = 38;
  static const int _damp = 700;
  static const int _initialBias = 72;
  static const int _initialN = 0x80;

  /// Decodes every `xn--` label of [domain]. Throws [FormatException] when a label is not valid punycode.
  static String toUnicode(String domain) {
    final labels = domain.split('.');
    for (var i = 0; i < labels.length; i++) {
      final label = labels[i];
      if (label.length >= 4 && label.substring(0, 4).toLowerCase() == 'xn--') {
        final decoded = _decode(label.substring(4));
        if (decoded == null) throw const FormatException('Invalid punycode label');
        labels[i] = decoded;
      }
    }
    return labels.join('.');
  }

  /// Encodes every non-ASCII label of [domain] to `xn--` punycode, after lower-casing it.
  static String toAscii(String domain) {
    final labels = domain.split('.');
    for (var i = 0; i < labels.length; i++) {
      final label = labels[i].toLowerCase();
      labels[i] = _isAscii(label) ? label : 'xn--${_encode(label)}';
    }
    return labels.join('.');
  }

  static bool _isAscii(String s) {
    for (final unit in s.codeUnits) {
      if (unit >= 0x80) return false;
    }
    return true;
  }

  static int _digitValue(int c) {
    if (c >= 0x61 && c <= 0x7a) return c - 0x61; // a-z
    if (c >= 0x41 && c <= 0x5a) return c - 0x41; // A-Z
    if (c >= 0x30 && c <= 0x39) return c - 0x30 + 26; // 0-9
    return -1;
  }

  static String _digitChar(int d) => String.fromCharCode(d < 26 ? 0x61 + d : 0x30 + d - 26);

  static int _threshold(int k, int bias) {
    if (k <= bias) return _tMin;
    if (k >= bias + _tMax) return _tMax;
    return k - bias;
  }

  static int _adapt(int delta, int numPoints, bool firstTime) {
    var d = firstTime ? delta ~/ _damp : delta ~/ 2;
    d += d ~/ numPoints;
    var k = 0;
    while (d > ((_base - _tMin) * _tMax) ~/ 2) {
      d ~/= _base - _tMin;
      k += _base;
    }
    return k + (((_base - _tMin + 1) * d) ~/ (d + _skew));
  }

  static String? _decode(String input) {
    final output = <int>[];
    var basicEnd = input.lastIndexOf('-');
    if (basicEnd < 0) basicEnd = 0;
    for (var i = 0; i < basicEnd; i++) {
      final c = input.codeUnitAt(i);
      if (c >= 0x80) return null;
      output.add(c);
    }
    var n = _initialN;
    var i = 0;
    var bias = _initialBias;
    var pos = basicEnd > 0 ? basicEnd + 1 : 0;
    while (pos < input.length) {
      final oldI = i;
      var w = 1;
      for (var k = _base; ; k += _base) {
        if (pos >= input.length) return null;
        final digit = _digitValue(input.codeUnitAt(pos++));
        if (digit < 0) return null;
        i += digit * w;
        final t = _threshold(k, bias);
        if (digit < t) break;
        w *= _base - t;
      }
      final count = output.length + 1;
      bias = _adapt(i - oldI, count, oldI == 0);
      n += i ~/ count;
      i %= count;
      output.insert(i, n);
      i++;
    }
    return String.fromCharCodes(output);
  }

  static String _encode(String input) {
    final codePoints = input.runes.toList();
    final out = StringBuffer();
    var b = 0;
    for (final c in codePoints) {
      if (c < 0x80) {
        out.writeCharCode(c);
        b++;
      }
    }
    var h = b;
    if (b > 0) out.write('-');
    var n = _initialN;
    var delta = 0;
    var bias = _initialBias;
    while (h < codePoints.length) {
      var m = 0x7fffffff;
      for (final c in codePoints) {
        if (c >= n && c < m) m = c;
      }
      delta += (m - n) * (h + 1);
      n = m;
      for (final c in codePoints) {
        if (c < n) delta++;
        if (c == n) {
          var q = delta;
          for (var k = _base; ; k += _base) {
            final t = _threshold(k, bias);
            if (q < t) break;
            out.write(_digitChar(t + (q - t) % (_base - t)));
            q = (q - t) ~/ (_base - t);
          }
          out.write(_digitChar(q));
          bias = _adapt(delta, h + 1, h == b);
          delta = 0;
          h++;
        }
      }
      delta++;
      n++;
    }
    return out.toString();
  }
}
