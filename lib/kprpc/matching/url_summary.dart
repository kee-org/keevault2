import 'package:public_suffix/public_suffix.dart';

import 'package:keevault/kprpc/matching/domain_name.dart';

/// The parts of a URL that KeePassRPC compares, as its `URLSummary` (URLSummary.cs) computes them.
///
/// The fields keep the case of the URL, as in C#. Only [domain] is lower-cased, because it comes from the domain parser.
class UrlSummary {
  const UrlSummary._(this.hostnameAndPort, this.hostnameOnly, this.port, this.domain);

  /// The host with its port (for a `file://` URL, the file path without the query string).
  final String hostnameAndPort;

  /// The host without the port (for a `file://` URL, the file path without the query string).
  final String hostnameOnly;

  /// The port, or an empty string.
  final String port;

  /// The parsed host, or null when there is no registrable domain (an IP address host, a host with no known suffix,
  /// `file://`, `data:`).
  final DomainName? domain;

  static final RegExp _ipv4 = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');

  /// True for an IPv4 dotted quad or a bracketed IPv6 literal, as the host part (port already removed).
  static bool isIpLiteral(String host) {
    if (host.startsWith('[') && host.endsWith(']')) return true;
    return _ipv4.hasMatch(host);
  }

  /// Port of `URLSummary.FromURL`. Does not throw for any string.
  static UrlSummary fromUrl(String url, SuffixRules suffixRules) {
    if (url.startsWith('data:')) return const UrlSummary._('', '', '', null);

    var isFile = false;
    final protocolIndex = url.indexOf('://');
    var hostAndPort = '';
    if (url.startsWith('file://')) {
      isFile = true;
      // The "host and port" of a file is the file name, everything except the query string.
      final qsIndex = url.indexOf('?');
      if (qsIndex > -1) {
        hostAndPort = url.substring(7, qsIndex);
      } else if (url.length > 7) {
        hostAndPort = url.substring(7);
      }
    } else if (protocolIndex > -1) {
      final excludingProtocol = url.substring(protocolIndex + 3);
      final pathStart = excludingProtocol.indexOf('/');
      if (pathStart > -1 && excludingProtocol.length > pathStart) {
        hostAndPort = url.substring(protocolIndex + 3, protocolIndex + 3 + pathStart);
      } else if (pathStart == -1) {
        // Already just a hostname and optional port.
        hostAndPort = excludingProtocol;
      }
    } else {
      // No protocol.
      final pathStart = url.indexOf('/');
      if (pathStart > -1 && url.length > pathStart) {
        hostAndPort = url.substring(0, pathStart);
      } else if (pathStart == -1) {
        hostAndPort = url;
      }
    }

    var hostnameOnly = hostAndPort;
    var portIndex = -1;
    DomainName? domain;

    if (!isFile) {
      final ipv6Bracket = hostAndPort.lastIndexOf(']');
      if (ipv6Bracket == hostAndPort.length - 1 && ipv6Bracket > 0) {
        portIndex = -1;
      } else {
        portIndex = hostAndPort.lastIndexOf(':');
      }
      // Guards against a Windows path without the file protocol.
      if (portIndex <= 1) portIndex = -1;

      hostnameOnly = hostAndPort.substring(0, portIndex > 0 ? portIndex : hostAndPort.length);
      // As KeePassRPC does (`URLSummary.IsIpAddressHost`, called from `URLSummary.Parse`): an IP literal has no
      // registrable domain. Parsed as labels, 192.168.1.10 would get the "domain" 1.10 and match 10.0.1.10 at Domain
      // accuracy, across networks. IP hosts can only match at hostname level (hostname and port, or hostname alone).
      if (!isIpLiteral(hostnameOnly)) {
        domain = DomainName.tryParse(hostnameOnly, suffixRules);
        if (domain == null || domain.registrableDomain == null) domain = null;
      }
    }

    final port = portIndex > 0 && portIndex + 1 < hostAndPort.length ? hostAndPort.substring(portIndex + 1) : '';
    return UrlSummary._(hostAndPort, hostnameOnly, port, domain);
  }
}
