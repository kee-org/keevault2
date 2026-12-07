import 'dart:convert';

import 'package:kdbx/kdbx.dart';
import 'package:keevault/kprpc/service/secret_field_guard.dart';
import 'package:keevault/logging/logger.dart';

/// Resolves the KeePass placeholders that KeePassRPC sends to the browser extension
/// as `resolvedValue`, for a deliberately small subset.
///
/// Supported (the same subset as KeePass's `SprCompileFlags.Deref`, which is
/// `EntryStrings | EntryStringsSpecial | References`):
///
/// * `{TITLE}`, `{USERNAME}`, `{URL}`, `{NOTES}`, `{PASSWORD}`, case-insensitive;
/// * `{S:<name>}` custom string (any string field, name matched case-insensitively);
/// * `{URL:SCM|HOST|PORT|PATH|QUERY|USERINFO|USERNAME|PASSWORD|RMVSCM}`, as
///   kdbx-placeholders computes them;
/// * `{REF:<T|U|P|A|N|I>@<T|U|P|A|N|I|O>:<text>}`, with the wanted and search field
///   letters case-insensitive, as in KeePass's `FindRefTarget`.
///
/// Everything else is returned exactly as written, including `{CMD:...}`, `{C:...}`,
/// `{CLIPBOARD}`, `{DT_*}`, `{NEWPASSWORD}`, `{APPDIR}`, `{T-CONV:...}`, `{HMACOTP}`,
/// `%ENV%` and so on. KeePass would expand the date, environment, path and text
/// transform placeholders, and `SprCompileFlags.Run` would run commands. This resolver
/// never does either.
///
/// Semantics (KeePass's `SprEngine` where kdbx-placeholders differs):
///
/// * A REF finds the first entry in the root group order (an entry's own entries before
///   its sub-groups, depth first, recycle bin included) whose search field contains the
///   text, compared case-insensitively. Partial matches count, so an ambiguous text
///   returns the first entry that contains it. The `@I:` search is the exception: the
///   text must be a 32-hex-digit UUID (case-insensitive) and must equal the entry's
///   UUID. Text that is not one matches nothing. A REF with no match is left unchanged.
/// * A value obtained through a placeholder (a field, a custom string or a REF) is
///   expanded in the context of the entry it came from. For a REF that is the
///   referenced entry, as KeePass compiles `FindRefTarget`'s entry (`sprSub.Entry`).
///   kdbx-placeholders uses the outer entry for this, which is different. URL component
///   results are not expanded further.
/// * Expansion is recursive, one level per value. A placeholder that would be expanded
///   at level [maxDepth] or deeper stays as literal text. So does a placeholder that is
///   already being expanded further up the same chain (the same entry and placeholder,
///   so a cycle such as A refs B refs A). Only the repeating placeholder stays literal.
///   Its siblings still expand. KeePass uses the same limit of 12 but returns an empty
///   string at that point; this resolver keeps the text.
/// * The text a placeholder expands to is not scanned again for placeholders in the
///   enclosing text. Each value is expanded before it is inserted, once.
/// * A known URL placeholder on an entry with an empty URL is empty. On a URL that is
///   not an absolute URL the placeholder is left unchanged and the kind is logged.
///
/// Other deliberate differences from `kdbx-placeholders`:
///
/// * `{S:name}` for a missing custom string is left unchanged (kdbx returns the text
///   `undefined`), and names are not restricted to letters.
/// * Unknown `{URL:xxx}` kinds are left unchanged (kdbx returns an empty string).
/// * Unparseable URLs are left unchanged (kdbx throws and fails the whole field).
/// * Searches use the decrypted value of protected fields. kdbx compares the
///   ProtectedValue's internal representation, so it never matches the plain text.
/// * Cycles and the depth limit do not throw (kdbx recurses without bound and overflows
///   on a cycle).
/// * A passkey private key (`KPEX_PASSKEY_PRIVATE*`, V2-C6) is never expanded. `{S:<name>}` for that name gives '', and
///   every value read from an entry is checked by `withoutKeyMaterial` (secret_field_guard.dart) before it is expanded or
///   inserted. The `@O:` search skips these strings.
///
/// URL parsing follows WHATWG `URL` (the browser's `new URL`), which kdbx-placeholders
/// uses, for the parts in use: lower-cased special-scheme hosts, default ports removed
/// from `HOST`, `PATH` of `/` for special schemes with no path, dot segments removed,
/// and percent-encoding of the characters the WHATWG sets encode. Not implemented: IDNA
/// and punycode host conversion, IPv4 number normalisation and host percent-decoding.
class PlaceholderResolver {
  PlaceholderResolver(this.file);

  final KdbxFile file;

  /// Maximum nesting of value expansions, as KeePass's `SprEngine.MaxRecursionDepth`.
  static const int maxDepth = 12;

  static final RegExp _token = RegExp(r'\{[^{}]+\}');
  static final RegExp _urlKind = RegExp(r'^URL:([A-Z]+)$', caseSensitive: false);
  static final RegExp _custom = RegExp(r'^S:(.+)$', caseSensitive: false, dotAll: true);
  static final RegExp _ref = RegExp(r'^REF:([TUPANI])@([TUPANIO]):(.+)$', caseSensitive: false, dotAll: true);
  static final RegExp _uuidText = RegExp(r'^[0-9a-fA-F]{32}$');

  static const Set<String> _urlKinds = {
    'SCM',
    'HOST',
    'PORT',
    'PATH',
    'QUERY',
    'USERINFO',
    'USERNAME',
    'PASSWORD',
    'RMVSCM',
  };

  /// Resolves the supported placeholders in [text] in the context of [entry].
  String resolve(String text, KdbxEntry entry) => _expandText(text, entry, 0, <String>[]);

  /// Resolves the same placeholders as [resolve].
  ///
  /// KeePassRPC's `GetPwEntryStringFromDereferencableValue` compiles username and
  /// password with `SprCompileFlags.All & ~SprCompileFlags.Run`. The extra flags it
  /// enables are the date, environment, path, auto-type, comment and text transform
  /// families, which this resolver never expands. KeePass's own field-level dereference
  /// set (`SprCompileFlags.Deref`) is `EntryStrings | EntryStringsSpecial | References`,
  /// which is the subset implemented here. So dereferencing is not limited to REF.
  String dereference(String text, KdbxEntry entry) => _expandText(text, entry, 0, <String>[]);

  /// Replaces each supported placeholder in [text]. [depth] is the number of value
  /// expansions enclosing [text]; [stack] holds the (entry, placeholder) pairs being
  /// expanded, so a repeat in it is a cycle.
  String _expandText(String text, KdbxEntry context, int depth, List<String> stack) {
    if (!text.contains('{')) return text;

    return text.replaceAllMapped(_token, (match) {
      final token = match.group(0)!;
      if (depth >= maxDepth) {
        l.w('Placeholder expansion stopped at the depth limit of $maxDepth');
        return token;
      }
      final key = '${context.uuid.uuid}|${token.toUpperCase()}';
      if (stack.contains(key)) return token;

      final resolved = _resolveToken(token, context);
      if (resolved == null) return token;
      // Every value read from an entry is checked against that entry's passkey private key, so a value reached through
      // a custom string or a REF cannot carry the key into the output (see secret_field_guard.dart). Only the key
      // material check runs here: this resolver also serves the SSH agent, whose passphrases may legitimately contain
      // the words "private key". The KeePassRPC mapper applies the full filterOutput to what it sends.
      final value = withoutKeyMaterial(resolved.context, resolved.value);
      if (!resolved.expand) return value;

      stack.add(key);
      try {
        return _expandText(value, resolved.context, depth + 1, stack);
      } finally {
        stack.removeLast();
      }
    });
  }

  /// Returns the raw value for one `{...}` token and the entry to expand it in, or null to
  /// leave the token unchanged.
  _Resolved? _resolveToken(String token, KdbxEntry entry) {
    final body = token.substring(1, token.length - 1);
    switch (body.toUpperCase()) {
      case 'TITLE':
        return _Resolved(_text(entry, KdbxKeyCommon.TITLE), entry);
      case 'USERNAME':
        return _Resolved(_text(entry, KdbxKeyCommon.USER_NAME), entry);
      case 'URL':
        return _Resolved(_text(entry, KdbxKeyCommon.URL), entry);
      case 'NOTES':
        return _Resolved(_text(entry, KdbxKeyCommon.NOTES), entry);
      case 'PASSWORD':
        return _Resolved(_text(entry, KdbxKeyCommon.PASSWORD), entry);
    }

    final urlMatch = _urlKind.firstMatch(body);
    if (urlMatch != null) {
      final part = _urlPart(urlMatch.group(1)!.toUpperCase(), entry);
      return part == null ? null : _Resolved(part, entry, expand: false);
    }

    final customMatch = _custom.firstMatch(body);
    if (customMatch != null) {
      final name = customMatch.group(1)!;
      // A passkey private key is never expanded: the token becomes '' whether or not the entry has the string.
      if (isPrivateKeyFieldName(name)) return _Resolved('', entry, expand: false);
      final value = entry.getString(KdbxKey(name));
      return value == null ? null : _Resolved(value.getText(), entry);
    }

    final refMatch = _ref.firstMatch(body);
    if (refMatch != null) {
      return _reference(
        wanted: refMatch.group(1)!.toUpperCase(),
        searchIn: refMatch.group(2)!.toUpperCase(),
        text: refMatch.group(3)!,
      );
    }

    return null;
  }

  _Resolved? _reference({required String wanted, required String searchIn, required String text}) {
    // kdbx-placeholders refuses REF for databases older than KDBX 3; so do we.
    if (file.header.version.major < 3) return null;

    final target = _findReferenceTarget(searchIn, text);
    if (target == null) return null;
    return _Resolved(_wantedValue(target, wanted), target);
  }

  KdbxEntry? _findReferenceTarget(String searchIn, String text) {
    if (searchIn == 'I') {
      if (!_uuidText.hasMatch(text)) return null;
      final wantedUuid = text.toUpperCase();
      for (final candidate in _allEntries()) {
        if (_uuidHex(candidate) == wantedUuid) return candidate;
      }
      return null;
    }

    final needle = text.toUpperCase();
    for (final candidate in _allEntries()) {
      if (_searchMatches(candidate, searchIn, needle)) return candidate;
    }
    return null;
  }

  bool _searchMatches(KdbxEntry entry, String searchIn, String needle) {
    if (searchIn == 'O') {
      // Passkey private keys are not searched, so a REF cannot be used to test what they contain.
      return entry.stringEntries.any(
        (s) => !isPrivateKeyFieldName(s.key.key) && (s.value?.getText() ?? '').toUpperCase().contains(needle),
      );
    }
    return _text(entry, _keyForCode(searchIn)).toUpperCase().contains(needle);
  }

  String _wantedValue(KdbxEntry entry, String wanted) {
    if (wanted == 'I') return _uuidHex(entry);
    return _text(entry, _keyForCode(wanted));
  }

  KdbxKey _keyForCode(String code) {
    switch (code) {
      case 'T':
        return KdbxKeyCommon.TITLE;
      case 'U':
        return KdbxKeyCommon.USER_NAME;
      case 'P':
        return KdbxKeyCommon.PASSWORD;
      case 'A':
        return KdbxKeyCommon.URL;
      case 'N':
        return KdbxKeyCommon.NOTES;
    }
    throw ArgumentError('no field for code $code');
  }

  /// Entries in the order kdbx-placeholders iterates them: a group's own entries before
  /// its sub-groups, depth first.
  Iterable<KdbxEntry> _allEntries() sync* {
    yield* _entriesOf(file.body.rootGroup);
  }

  Iterable<KdbxEntry> _entriesOf(KdbxGroup group) sync* {
    yield* group.entries.values;
    for (final sub in group.groups.values) {
      yield* _entriesOf(sub);
    }
  }

  String _text(KdbxEntry entry, KdbxKey key) => entry.getString(key)?.getText() ?? '';

  /// The UUID as 32 upper-case hex characters, the form KeePass and kdbx-placeholders use.
  String _uuidHex(KdbxEntry entry) {
    final bytes = entry.uuid.toBytes();
    final buffer = StringBuffer();
    for (final b in bytes) {
      buffer.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString().toUpperCase();
  }

  String? _urlPart(String kind, KdbxEntry entry) {
    if (!_urlKinds.contains(kind)) return null;

    final url = _text(entry, KdbxKeyCommon.URL);
    if (url.isEmpty) return '';
    if (kind == 'RMVSCM') return _removeScheme(url);

    final parsed = _ParsedUrl.parse(url);
    if (parsed == null) {
      l.w('Placeholder {URL:$kind} left unchanged: the entry URL is not an absolute URL');
      return null;
    }

    switch (kind) {
      case 'SCM':
        return parsed.scheme;
      case 'HOST':
        return parsed.hostWithPort;
      case 'PORT':
        return (parsed.port ?? (parsed.scheme == 'https' ? 443 : 80)).toString();
      case 'PATH':
        return parsed.pathname;
      case 'QUERY':
        return parsed.search;
      case 'USERINFO':
        // kdbx-placeholders joins the two parts unconditionally, so an empty
        // user info gives ':'.
        return '${parsed.username}:${parsed.password}';
      case 'USERNAME':
        return parsed.username;
      case 'PASSWORD':
        return parsed.password;
    }
    return null;
  }

  /// kdbx-placeholders' `removeScheme`, character for character.
  static String _removeScheme(String url) {
    final netScheme = url.indexOf('://');
    final shScheme = url.indexOf(':/');
    final smpScheme = url.indexOf(':');
    if (netScheme < 0 && shScheme < 0 && smpScheme < 0) return url;

    var min = -1;
    for (final i in [netScheme, shScheme, smpScheme]) {
      if (i >= 0 && (min < 0 || i < min)) min = i;
    }
    if (min == netScheme) return url.substring(min + 3);
    if (min == shScheme) return url.substring(min + 2);
    return url.substring(min + 1);
  }
}

/// A raw value found for a placeholder, the entry to expand it in, and whether its text
/// still has placeholders to expand (URL component results do not).
class _Resolved {
  const _Resolved(this.value, this.context, {this.expand = true});

  final String value;
  final KdbxEntry context;
  final bool expand;
}

/// The WHATWG URL components that the URL placeholders use, parsed from the raw text.
///
/// `Uri` is not used because it decodes some percent-encoded characters (for example
/// `%7E` becomes `~`), which WHATWG `URL` keeps, and the placeholders must return the
/// text as the browser would.
class _ParsedUrl {
  _ParsedUrl({
    required this.scheme,
    required this.username,
    required this.password,
    required this.host,
    required this.port,
    required this.pathname,
    required this.search,
  });

  /// Lower-case, without the colon.
  final String scheme;

  /// Percent-encoded, as WHATWG keeps them.
  final String username;
  final String password;

  /// Lower-case for special schemes, with IPv6 literals in brackets.
  final String host;

  /// Explicit port that is not the scheme's default, or null.
  final int? port;
  final String pathname;

  /// Empty, or `?` followed by the encoded query.
  final String search;

  String get hostWithPort => port == null ? host : '$host:$port';

  static const Map<String, int> _specialDefaultPorts = {'ftp': 21, 'http': 80, 'https': 443, 'ws': 80, 'wss': 443};
  static const Set<String> _specialSchemes = {'ftp', 'file', 'http', 'https', 'ws', 'wss'};

  static final RegExp _schemePrefix = RegExp(r'^([a-zA-Z][a-zA-Z0-9+.\-]*):');
  static final RegExp _digits = RegExp(r'^[0-9]+$');

  /// Returns null where WHATWG `new URL` throws: no scheme, an empty host for a special
  /// scheme, or a port that is not a number in range.
  static _ParsedUrl? parse(String input) {
    final trimmed = input.trim();
    final schemeMatch = _schemePrefix.firstMatch(trimmed);
    if (schemeMatch == null) return null;

    final scheme = schemeMatch.group(1)!.toLowerCase();
    final special = _specialSchemes.contains(scheme);
    var rest = trimmed.substring(schemeMatch.end);

    // Backslashes are slashes in the path and authority of special URLs, not in the
    // query or fragment.
    final headEnd = _indexOfAny(rest, '?#');
    var head = rest.substring(0, headEnd);
    if (special) head = head.replaceAll('\\', '/');
    rest = head + rest.substring(headEnd);

    var hasAuthority = false;
    if (special) {
      // Any run of slashes before the authority of a special URL is ignored.
      rest = rest.replaceFirst(RegExp(r'^/+'), '');
      hasAuthority = true;
    } else if (rest.startsWith('//')) {
      rest = rest.substring(2);
      hasAuthority = true;
    }

    var authority = '';
    if (hasAuthority) {
      final authorityEnd = _indexOfAny(rest, '/?#');
      authority = rest.substring(0, authorityEnd);
      rest = rest.substring(authorityEnd);
    }

    var userInfo = '';
    var hostPort = authority;
    final at = authority.lastIndexOf('@');
    if (at >= 0) {
      userInfo = authority.substring(0, at);
      hostPort = authority.substring(at + 1);
    }

    String hostText;
    String? portText;
    if (hostPort.startsWith('[')) {
      final close = hostPort.indexOf(']');
      if (close < 0) return null;
      hostText = hostPort.substring(0, close + 1);
      final after = hostPort.substring(close + 1);
      if (after.isNotEmpty) {
        if (!after.startsWith(':')) return null;
        portText = after.substring(1);
      }
    } else {
      final colon = hostPort.indexOf(':');
      hostText = colon < 0 ? hostPort : hostPort.substring(0, colon);
      if (colon >= 0) portText = hostPort.substring(colon + 1);
      if (portText != null && portText.contains(':')) return null;
    }
    if (special) hostText = hostText.toLowerCase();
    if (special && hostText.isEmpty && scheme != 'file') return null;

    int? port;
    if (portText != null && portText.isNotEmpty) {
      if (!_digits.hasMatch(portText)) return null;
      final value = int.tryParse(portText);
      if (value == null || value > 65535) return null;
      if (_specialDefaultPorts[scheme] != value) port = value;
    }

    final pathEnd = _indexOfAny(rest, '?#');
    var path = rest.substring(0, pathEnd);
    final after = rest.substring(pathEnd);
    var query = '';
    if (after.startsWith('?')) {
      final hash = after.indexOf('#');
      query = hash < 0 ? after.substring(1) : after.substring(1, hash);
    }

    if (special && !path.startsWith('/')) path = '/$path';
    if (path.startsWith('/')) path = _removeDotSegments(path);

    final encodedQuery = _encode(query, special ? _specialQueryEncodeSet : _queryEncodeSet);
    final colonUser = userInfo.indexOf(':');
    final username = colonUser < 0 ? userInfo : userInfo.substring(0, colonUser);
    final password = colonUser < 0 ? '' : userInfo.substring(colonUser + 1);

    return _ParsedUrl(
      scheme: scheme,
      username: _encode(username, _userinfoEncodeSet),
      password: _encode(password, _userinfoEncodeSet),
      host: hostText,
      port: port,
      pathname: _encode(path, _pathEncodeSet),
      search: query.isEmpty ? '' : '?$encodedQuery',
    );
  }

  /// Index of the first of [chars] in [text], or the length of [text] when none is present.
  static int _indexOfAny(String text, String chars) {
    for (var i = 0; i < text.length; i++) {
      if (chars.contains(text[i])) return i;
    }
    return text.length;
  }

  /// WHATWG path normalisation for a path that starts with `/`: `.` and `..` segments
  /// (also in their percent-encoded `%2e` forms) are removed.
  static String _removeDotSegments(String path) {
    final segments = path.split('/');
    final out = <String>[];
    for (var i = 1; i < segments.length; i++) {
      final segment = segments[i];
      final last = i == segments.length - 1;
      final lower = segment.toLowerCase();
      if (lower == '.' || lower == '%2e') {
        if (last) out.add('');
      } else if (lower == '..' || lower == '.%2e' || lower == '%2e.' || lower == '%2e%2e') {
        if (out.isNotEmpty) out.removeLast();
        if (last) out.add('');
      } else {
        out.add(segment);
      }
    }
    return '/${out.join('/')}';
  }

  // WHATWG percent-encode sets. Code points outside ASCII are always encoded.
  static bool _c0Control(int c) => c < 0x20 || c > 0x7E;

  static bool _queryEncodeSet(int c) => _c0Control(c) || c == 0x20 || c == 0x22 || c == 0x23 || c == 0x3C || c == 0x3E;

  static bool _specialQueryEncodeSet(int c) => _queryEncodeSet(c) || c == 0x27;

  static bool _pathEncodeSet(int c) => _queryEncodeSet(c) || c == 0x3F || c == 0x60 || c == 0x7B || c == 0x7D;

  static bool _userinfoEncodeSet(int c) => _pathEncodeSet(c) || '/:;=@[\\]^|'.codeUnits.contains(c);

  static String _encode(String input, bool Function(int) inSet) {
    final buffer = StringBuffer();
    for (final rune in input.runes) {
      if (rune < 0x80 && !inSet(rune)) {
        buffer.writeCharCode(rune);
        continue;
      }
      for (final b in utf8.encode(String.fromCharCodes([rune]))) {
        buffer.write('%${b.toRadixString(16).toUpperCase().padLeft(2, '0')}');
      }
    }
    return buffer.toString();
  }
}
