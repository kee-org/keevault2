import 'package:public_suffix/public_suffix.dart';

import 'package:keevault/kprpc/matching/domain_name.dart';

/// The outcome of [RpIdValidator.validate]. [reason] is null when the origin and RP ID are accepted.
class RpIdCheck {
  const RpIdCheck._(this.reason);

  /// Accepted.
  static const RpIdCheck accepted = RpIdCheck._(null);

  /// Rejected for [reason], one of: `origin`, `insecure`, `length`, `syntax`, `not-a-suffix`, `single-label`,
  /// `public-suffix`, `public-suffix-list-unavailable`.
  factory RpIdCheck.rejected(String reason) => RpIdCheck._(reason);

  final String? reason;

  bool get isValid => reason == null;
}

/// Server-side origin and RP ID rules. Port of KeePassRPC `Passkeys/RpIdValidator.cs` (plan sections 14.3 items 4 and
/// 5, and 8.2).
///
/// The origin must be the exact serialisation of an https origin, or of an http origin on the localhost family. The
/// RP ID must be a lower-case DNS name equal to the origin host or one of its whole-label suffixes, and must not be a
/// public suffix (including private suffixes such as github.io). Single-label names other than localhost are rejected.
///
/// The public suffix check uses the same list as the URL matching code ([DefaultSuffixRules], loaded from
/// `assets/public_suffix_list.dat` at start-up). When no list is available the check fails closed. `localhost` is
/// accepted before that check, as it is in the C# code, so it never needs the list.
class RpIdValidator {
  RpIdValidator._();

  static const int maxRpIdLength = 253;

  // `$` in Dart matches only at the very end of the input. The C# regular expressions match before a final newline
  // too, so "https://example.com\n" was accepted there. It is rejected here.
  static final RegExp _dnsName = RegExp(r'^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)*$');

  static final RegExp _originShape = RegExp(r'^(https|http)://(\[[0-9a-f:]+\]|[a-z0-9.-]+)(:([0-9]{1,5}))?$');

  static final RegExp _localhostIpv4 = RegExp(r'^127\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$');

  /// Checks [origin] and [rpId] together. Pass [suffixRules] to use a specific list; by default the app's list
  /// ([DefaultSuffixRules.rules]) is used, and if that has not been loaded the RP ID is rejected unless it is localhost.
  static RpIdCheck validate(String? origin, String? rpId, {SuffixRules? suffixRules}) {
    final parsed = _parseOrigin(origin);
    if (parsed == null) return RpIdCheck.rejected('origin');
    if (parsed.scheme == 'http' && !_isLocalhostFamily(parsed.host)) return RpIdCheck.rejected('insecure');
    return _validateRpId(parsed.host, rpId, suffixRules ?? DefaultSuffixRules.rules);
  }

  static RpIdCheck _validateRpId(String host, String? rpId, SuffixRules? rules) {
    if (rpId == null || rpId.isEmpty || rpId.length > maxRpIdLength) return RpIdCheck.rejected('length');
    if (!_dnsName.hasMatch(rpId)) return RpIdCheck.rejected('syntax');
    if (!(host == rpId || host.endsWith('.$rpId'))) return RpIdCheck.rejected('not-a-suffix');
    if (rpId == 'localhost') return RpIdCheck.accepted;
    if (!rpId.contains('.')) return RpIdCheck.rejected('single-label');
    if (rules == null) return RpIdCheck.rejected('public-suffix-list-unavailable');
    if (!_isRegistrableName(rpId, rules)) return RpIdCheck.rejected('public-suffix');
    return RpIdCheck.accepted;
  }

  // Accepts only the exact serialisation: lower case, no userinfo, path, query or fragment, no default port.
  static _Origin? _parseOrigin(String? origin) {
    if (origin == null) return null;
    final match = _originShape.firstMatch(origin);
    if (match == null) return null;

    final scheme = match.group(1)!;
    final host = match.group(2)!;
    final portDigits = match.group(4);
    if (portDigits != null && !_isCanonicalNonDefaultPort(scheme, portDigits)) return null;
    if (!host.startsWith('[') && !_dnsName.hasMatch(host)) return null;
    return _Origin(scheme, host);
  }

  static bool _isCanonicalNonDefaultPort(String scheme, String digits) {
    final port = int.tryParse(digits);
    if (port == null || port <= 0 || port > 65535 || port.toString() != digits) return false;

    final defaultPort = scheme == 'https' ? 443 : 80;
    return port != defaultPort;
  }

  static bool _isLocalhostFamily(String host) {
    return host == 'localhost' || host.endsWith('.localhost') || _localhostIpv4.hasMatch(host) || host == '[::1]';
  }

  // A registrable name has a registrable domain under the suffix list. A public or private suffix has none, and a
  // name the parser rejects (it throws in the C# code) has none either.
  static bool _isRegistrableName(String name, SuffixRules rules) {
    return DomainName.tryParse(name, rules)?.registrableDomain != null;
  }
}

class _Origin {
  const _Origin(this.scheme, this.host);

  final String scheme;
  final String host;
}
