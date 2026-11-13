import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart' show KdbxFormat;
import 'package:keevault/kprpc/matching/domain_name.dart';
import 'package:keevault/kprpc/matching/idn.dart';
import 'package:keevault/kprpc/matching/url_summary.dart';
import 'package:public_suffix/public_suffix.dart';

import 'test_suffix_rules.dart';

// Ports of KeePassRPCTest/URLSummaryTest.cs (the URLSummary cases) and the URL parts of URLMatchTest.cs, plus IPs,
// IDNs, ports, file:// and data: URLs. The accuracy table itself is in csharp_accuracy_cases.g.dart and is checked in
// match_accuracy_test.dart.

void main() {
  late SuffixRules rules;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    KdbxFormat.dartWebWorkaround = kIsWeb;
    rules = kTestSuffixRules;
  });

  UrlSummary summarise(String url) => UrlSummary.fromUrl(url, rules);

  group('URLSummaryTest.cs', () {
    test('StandardHttpWithPath', () {
      final s = summarise('http://www.google.com/any/path');
      expect(s.hostnameAndPort, 'www.google.com');
      expect(s.port, '');
      expect(s.domain!.registrableDomain, 'google.com');
    });

    test('StandardLocalFile', () {
      final s = summarise('file://c/any/path/file.ext');
      expect(s.hostnameAndPort, 'c/any/path/file.ext');
      expect(s.port, '');
      expect(s.domain, isNull);
    });

    test('MalformedLocalFileWithoutExtension', () {
      final s = summarise(r'c:\any\path\file');
      expect(s.hostnameAndPort, r'c:\any\path\file');
      expect(s.port, '');
      expect(s.domain, isNull);
    });

    test('MalformedLocalFileWithExtension', () {
      final s = summarise(r'c:\any\path\file.ext');
      expect(s.hostnameAndPort, r'c:\any\path\file.ext');
      expect(s.port, '');
      expect(s.domain!.tld, 'ext');
    });

    test('StandardHttpsWithPortAndPath', () {
      final s = summarise('http://www.google.com:12345/any/path');
      expect(s.hostnameAndPort, 'www.google.com:12345');
      expect(s.port, '12345');
      expect(s.domain!.registrableDomain, 'google.com');
    });

    test('StandardData', () {
      final s = summarise('data:,_www.google.com');
      expect(s.hostnameAndPort, '');
      expect(s.port, '');
      expect(s.domain, isNull);
    });

    test('DataEndingWithQSAndFile', () {
      final s = summarise('data:,_www.google.com?anything.file://');
      expect(s.hostnameAndPort, '');
      expect(s.domain, isNull);
    });

    test('DataEndingWithFile', () {
      final s = summarise('data:,_www.google.com.file://');
      expect(s.hostnameAndPort, '');
      expect(s.domain, isNull);
    });

    test('DataEndingWithQSAndHttps', () {
      final s = summarise('data:,_www.google.com?anything.https://');
      expect(s.hostnameAndPort, '');
      expect(s.domain, isNull);
    });
  });

  group('hosts, ports and protocols', () {
    test('no protocol: host and port up to the first slash', () {
      final s = summarise('example.com:8080/path');
      expect(s.hostnameAndPort, 'example.com:8080');
      expect(s.hostnameOnly, 'example.com');
      expect(s.port, '8080');
      expect(s.domain!.registrableDomain, 'example.com');
    });

    test('a trailing colon with no port gives no port', () {
      final s = summarise('https://example.com:/x');
      expect(s.hostnameAndPort, 'example.com:');
      expect(s.port, '');
    });

    test('a single-label host has no domain, but keeps its port', () {
      final s = summarise('http://docker:9000/#/auth');
      expect(s.hostnameOnly, 'docker');
      expect(s.port, '9000');
      expect(s.domain, isNull);
    });

    test('a host with no protocol and no path', () {
      final s = summarise('www.kee.pm');
      expect(s.hostnameAndPort, 'www.kee.pm');
      expect(s.domain!.registrableDomain, 'kee.pm');
    });

    test('host case is kept in the summary but not in the domain', () {
      final s = summarise('https://WWW.Example.COM/');
      expect(s.hostnameOnly, 'WWW.Example.COM');
      expect(s.domain!.hostname, 'www.example.com');
      expect(s.domain!.registrableDomain, 'example.com');
    });

    test('a file URL keeps the path without the query, and has no domain', () {
      final s = summarise('file:///home/user/doc.html?x=1');
      expect(s.hostnameAndPort, '/home/user/doc.html');
      expect(s.port, '');
      expect(s.domain, isNull);
    });

    test('an IPv6 literal keeps its brackets, port and no domain', () {
      final s = summarise('https://[FEDC:BA98:7654:3210:FEDC:BA98:7654:3210]:1234/path');
      expect(s.hostnameOnly, '[FEDC:BA98:7654:3210:FEDC:BA98:7654:3210]');
      expect(s.port, '1234');
      expect(s.domain, isNull);
    });

    test('an empty string has no host and no domain', () {
      final s = summarise('');
      expect(s.hostnameAndPort, '');
      expect(s.domain, isNull);
    });
  });

  group('IP literals have no registrable domain (deliberate deviation from C#)', () {
    // C# parses a dotted quad as labels, so 192.168.1.10 got the "domain" 1.10 and matched 10.0.1.10 at Domain accuracy.
    // Kee Vault never does that: an IP literal has no domain, so it can only match at hostname level.
    test('IPv4 keeps its port and host, and has no domain', () {
      final s = summarise('http://192.168.1.10:8080/admin');
      expect(s.hostnameAndPort, '192.168.1.10:8080');
      expect(s.hostnameOnly, '192.168.1.10');
      expect(s.port, '8080');
      expect(s.domain, isNull);
    });

    test('IPv4 without a port has no domain', () {
      expect(summarise('http://192.168.1.10/').domain, isNull);
    });

    test('a bracketed IPv6 literal has no domain', () {
      expect(summarise('https://[fedc:ba98::1]:443/x').domain, isNull);
      expect(summarise('https://[fedc:ba98::1]/x').domain, isNull);
    });

    test('a host that only looks numeric is still parsed (not an IPv4 literal)', () {
      expect(summarise('https://1.example.com/').domain!.registrableDomain, 'example.com');
      expect(summarise('https://999.888.777.666.example/').domain, isNotNull);
    });
  });

  group('public suffix rules, as DomainPublicSuffix', () {
    test('a plain registrable domain', () {
      expect(summarise('https://a.b.example.co.uk/').domain!.registrableDomain, 'example.co.uk');
      expect(summarise('https://a.b.example.co.uk/').domain!.subDomain, 'a.b');
      expect(summarise('https://a.b.example.co.uk/').domain!.tld, 'co.uk');
    });

    test('a host that is itself a public suffix has no domain (C# Substring throws)', () {
      expect(summarise('https://co.uk/').domain, isNull);
    });

    test('an exception rule: www.ck is registrable, not a suffix', () {
      expect(summarise('https://www.ck/').domain!.registrableDomain, 'www.ck');
    });

    test('a wildcard rule: a.b.ck has the suffix b.ck, so the registrable domain is a.b.ck', () {
      expect(summarise('https://a.b.ck/').domain!.registrableDomain, 'a.b.ck');
    });

    test('a wildcard rule with no label left of the suffix has no domain', () {
      expect(summarise('https://b.ck/').domain, isNull);
    });

    test('local and dot-prefixed hosts have no domain', () {
      expect(summarise('http://octopi.local').domain, isNull);
      expect(summarise('https://.homedepot.com').domain, isNull);
    });
  });

  group('IDN (Unicode and punycode forms do not match each other)', () {
    test('a Unicode host keeps its Unicode labels', () {
      final s = summarise('https://bücher.example/');
      expect(s.hostnameOnly, 'bücher.example');
      expect(s.domain!.registrableDomain, 'bücher.example');
    });

    test('a punycode host gives punycode labels', () {
      final s = summarise('https://xn--bcher-kva.example/');
      expect(s.domain!.registrableDomain, 'xn--bcher-kva.example');
      expect(s.domain!.domain, 'xn--bcher-kva');
    });

    test('the two forms have different registrable domains', () {
      expect(
        summarise('https://bücher.example/').domain!.registrableDomain ==
            summarise('https://xn--bcher-kva.example/').domain!.registrableDomain,
        isFalse,
      );
    });

    test('a punycode label under a public suffix is decoded for the suffix lookup', () {
      final s = summarise('https://xn--bcher-kva.xn--p1ai/');
      expect(s.domain, isNotNull);
      expect(s.domain!.registrableDomain, 'xn--bcher-kva.xn--p1ai');
    });
  });

  group('Idn (RFC 3492 vectors)', () {
    test('decode', () {
      expect(Idn.toUnicode('xn--bcher-kva.example'), 'bücher.example');
      expect(Idn.toUnicode('xn--mnchen-3ya.de'), 'münchen.de');
      expect(Idn.toUnicode('xn--wgv71a119e.jp'), '日本語.jp');
      expect(Idn.toUnicode('example.com'), 'example.com');
    });

    test('encode', () {
      expect(Idn.toAscii('bücher.example'), 'xn--bcher-kva.example');
      expect(Idn.toAscii('münchen.de'), 'xn--mnchen-3ya.de');
      expect(Idn.toAscii('日本語.jp'), 'xn--wgv71a119e.jp');
      expect(Idn.toAscii('Example.COM'), 'example.com');
    });

    test('an invalid punycode label is rejected', () {
      expect(() => Idn.toUnicode('xn--9.example'), throwsFormatException);
    });
  });

  group('DomainName.tryParse', () {
    test('returns null for blank input', () {
      expect(DomainName.tryParse('', rules), isNull);
      expect(DomainName.tryParse(null, rules), isNull);
    });

    test('a domain that is a public suffix, or has no suffix, gives no registrable domain', () {
      expect(DomainName.tryParse('localhost', rules)?.registrableDomain, isNull);
    });

    test('the parts of a host', () {
      final d = DomainName.tryParse('WWW.example.org', rules)!;
      expect(d.hostname, 'www.example.org');
      expect(d.registrableDomain, 'example.org');
      expect(d.tld, 'org');
    });
  });
}
