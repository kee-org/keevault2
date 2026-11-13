/// The URLs of one item after mapping.
class MappedUrls {
  /// The first real URL, or the single junk value kept as-is when nothing else is present.
  final String? primary;

  /// Other real URLs in source order, deduplicated, never containing [primary].
  final List<String> extra;

  /// Android package names from `android://…@pkg/` and `androidapp://pkg`, deduplicated.
  final List<String> androidPackages;

  /// Number of `iosapp://` entries, which have no equivalent in a KDBX entry.
  final int iosAppsDropped;

  const MappedUrls({this.primary, this.extra = const [], this.androidPackages = const [], this.iosAppsDropped = 0});
}

final _webSchemes = {'http', 'https', 'ftp', 'sftp', 'ssh'};
final _schemePattern = RegExp(r'^([a-zA-Z][a-zA-Z0-9+.-]*)://');
final _bareSchemePattern = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:');
final _portOnlyPattern = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:\d*(/|$)');
final _hostPattern = RegExp(r'^[a-z0-9_-]+(\.[a-z0-9_-]+)*\.?$');

/// Maps the URL-like values of one item (for example a CSV `url` column, or several `login_uri` values).
///
/// Values are trimmed and empty ones skipped. Android app references never become URLs. Other values count as real
/// URLs when they have an http, https, ftp, sftp or ssh scheme, or no scheme but look like a host. Anything else
/// (such as `chrome://`, `about:` or `n/a`) is ignored, except that a single junk value on its own is kept as the
/// primary URL so that nothing the user typed is lost.
MappedUrls mapUrls(Iterable<String?> raw) {
  final realUrls = <String>[];
  final packages = <String>[];
  var iosDropped = 0;
  var hasAppReference = false;
  var nonEmptyCount = 0;
  String? lastJunk;

  for (final item in raw) {
    final value = item?.trim() ?? '';
    if (value.isEmpty) continue;
    nonEmptyCount++;
    final lower = value.toLowerCase();

    if (lower.startsWith('android://')) {
      hasAppReference = true;
      final pkg = _androidPackage(value);
      if (pkg != null && !packages.contains(pkg)) packages.add(pkg);
      continue;
    }
    if (lower.startsWith('androidapp://')) {
      hasAppReference = true;
      final pkg = _cutAtPathStart(value.substring('androidapp://'.length));
      if (pkg.isNotEmpty && !packages.contains(pkg)) packages.add(pkg);
      continue;
    }
    if (lower.startsWith('iosapp://')) {
      hasAppReference = true;
      iosDropped++;
      continue;
    }

    if (_isRealUrl(value)) {
      if (!realUrls.contains(value)) realUrls.add(value);
    } else {
      lastJunk = value;
    }
  }

  if (realUrls.isEmpty) {
    final soleValue = !hasAppReference && nonEmptyCount == 1 ? lastJunk : null;
    return MappedUrls(primary: soleValue, androidPackages: packages, iosAppsDropped: iosDropped);
  }

  return MappedUrls(
    primary: realUrls.first,
    extra: realUrls.skip(1).toList(),
    androidPackages: packages,
    iosAppsDropped: iosDropped,
  );
}

/// The host of [url], lower-cased, or null when there is none. A missing scheme is tolerated, so
/// `bank.example.com/login` gives `bank.example.com`. A scheme-less value must look like a host (see [mapUrls]).
String? hostOf(String url) {
  var value = url.trim();
  if (value.isEmpty) return null;
  if (!_schemePattern.hasMatch(value)) {
    if (!_looksLikeHost(value)) return null;
    value = 'http://$value';
  }
  final host = Uri.tryParse(value)?.host.toLowerCase();
  return (host == null || host.isEmpty) ? null : host;
}

bool _isRealUrl(String value) {
  final scheme = _schemePattern.firstMatch(value)?.group(1)?.toLowerCase();
  if (scheme != null) return _webSchemes.contains(scheme);
  // `about:blank`, `mailto:x`, `chrome:settings`: a scheme with no `//` that is not a host with a port.
  if (_bareSchemePattern.hasMatch(value) && !_portOnlyPattern.hasMatch(value)) return false;
  return _looksLikeHost(value);
}

/// No whitespace, and the host part (before any port, path, query or fragment) is `localhost` or contains a dot.
bool _looksLikeHost(String value) {
  if (value.contains(RegExp(r'\s'))) return false;
  var host = value.split(RegExp(r'[/?#]')).first;
  final colon = host.lastIndexOf(':');
  if (colon >= 0 && RegExp(r'^\d*$').hasMatch(host.substring(colon + 1))) {
    host = host.substring(0, colon);
  }
  host = host.toLowerCase();
  if (host.isEmpty) return false;
  if (host != 'localhost' && !host.contains('.')) return false;
  return _hostPattern.hasMatch(host);
}

/// `android://<anything>@<package>/`: the package is the text after the last `@`, up to any path.
String? _androidPackage(String value) {
  final at = value.lastIndexOf('@');
  if (at < 0) return null;
  final pkg = _cutAtPathStart(value.substring(at + 1));
  return pkg.isEmpty ? null : pkg;
}

String _cutAtPathStart(String s) {
  final end = s.indexOf('/');
  return (end < 0 ? s : s.substring(0, end)).trim();
}
