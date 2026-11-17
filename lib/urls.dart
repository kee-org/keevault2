import 'dart:collection';

import 'package:public_suffix/public_suffix.dart';

class KeeVaultURL {
  PublicSuffix publicSuffixUrl;
  KeeVaultURL(this.publicSuffixUrl);

  /// The domain to show and compare: the registrable domain, or the whole host for an IP literal. The public suffix
  /// list would split 192.168.0.1 into "0.1", so an IP address has no registrable domain.
  String? get domain {
    final host = publicSuffixUrl.sourceUrl.host;
    if (isIpHost(host)) return host;
    return publicSuffixUrl.domain;
  }

  /// True for an IPv4 dotted quad or an IPv6 literal, with or without brackets. Uri's parsers accept exactly the
  /// same forms (and work on web, unlike dart:io's InternetAddress).
  static bool isIpHost(String host) {
    final unbracketed = host.startsWith('[') && host.endsWith(']') ? host.substring(1, host.length - 1) : host;
    try {
      Uri.parseIPv4Address(unbracketed);
      return true;
    } on FormatException {
      // not IPv4
    }
    try {
      Uri.parseIPv6Address(unbracketed);
      return true;
    } on FormatException {
      return false;
    }
  }
}

class Urls {
  Urls._privateConstructor();

  static final Urls _instance = Urls._privateConstructor();

  static Urls get instance => _instance;

  final HashMap<String, KeeVaultURL> _cache = HashMap<String, KeeVaultURL>();

  KeeVaultURL? parse(String? text) {
    if (text == null) {
      return null;
    }
    if (_cache.containsKey(text)) {
      return _cache[text];
    }
    final uri = _normalizeUrl(text);
    if (uri == null) {
      return null;
    }
    final parsedUrl = PublicSuffix.fromString(text, leniency: Leniency.allowAll);

    final kvurl = parsedUrl != null ? KeeVaultURL(parsedUrl) : null;
    return kvurl;
  }

  Uri? _normalizeUrl(String url) {
    if (url.isEmpty) {
      return null;
    }
    try {
      var urlToParse = url;
      if (!url.contains('://')) {
        urlToParse = 'http://$url';
      }
      final parsed = Uri.parse(urlToParse);
      var ret = parsed;
      if (!parsed.hasScheme) {
        ret = parsed.replace(scheme: 'https');
      }
      final resolved = ret.resolve('/');
      return resolved;
    } catch (e) {
      return null;
    }
  }
}

final Urls urls = Urls.instance;

/// The registrable domain (public suffix plus one label, e.g. `example.co.uk`) of [input], which may be a URL (with or
/// without a scheme, port, path ...) or a bare host. Lower case. Null if there is none: empty or unparsable input, a
/// host that is itself a public suffix (`co.uk`), a single label (`localhost`), an IP address, or anything with a
/// user name or password in it (such as an email address).
///
/// Used to normalise the domains of the per-domain URL match accuracy overrides, which autofill and the Kee browser
/// extension look up by exactly this value. Needs the public suffix list to have been initialised.
String? registrableDomainOf(String input) {
  final text = input.trim();
  if (text.isEmpty || text.contains(RegExp(r'\s'))) return null;
  final uri = Uri.tryParse(text.contains('://') ? text : 'https://$text');
  if (uri == null || uri.userInfo.isNotEmpty) return null;
  final host = uri.host.toLowerCase();
  if (host.isEmpty || KeeVaultURL.isIpHost(host)) return null;
  return urls.parse('https://$host')?.publicSuffixUrl.domain?.toLowerCase();
}

/// Like [registrableDomainOf] for a bare [host], but falls back to the (trimmed, lower case) host itself when it has no
/// registrable domain, which includes IP addresses. For comparing two hosts, not for validating user input.
String registrableDomainOrHost(String host) {
  final h = host.trim().toLowerCase();
  if (KeeVaultURL.isIpHost(h)) return h;
  return urls.parse('https://$h')?.publicSuffixUrl.domain?.toLowerCase() ?? h;
}
