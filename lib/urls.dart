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
