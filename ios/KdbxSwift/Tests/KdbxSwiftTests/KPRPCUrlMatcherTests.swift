import XCTest
@testable import KdbxSwift

final class KPRPCUrlMatcherTests: XCTestCase {
    /// A stand-in for the public suffix list. It deliberately gives "3.4" for 1.2.3.4 to show that IP addresses are
    /// never given a registrable domain, whatever the lookup says.
    /// Stands in for punycode: non-ASCII labels become `xn--` and the scalars in hex.
    private let resolver = KPRPCHostResolver(
        asciiHost: { host in
            host.split(separator: ".", omittingEmptySubsequences: false).map { label in
                label.utf8.allSatisfy { $0 < 0x80 }
                    ? String(label)
                    : "xn--" + label.unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: "-")
            }.joined(separator: ".")
        },
        registrableDomain: { host in
            let labels = host.split(separator: ".").map(String.init)
            guard labels.count >= 2 else { return nil }
            let last2 = labels.suffix(2).joined(separator: ".")
            if ["co.uk", "com.au"].contains(last2) {
                return labels.count >= 3 ? labels.suffix(3).joined(separator: ".") : nil
            }
            return last2
        })

    private func url(_ identifier: String) -> KPRPCUrlRequest {
        KPRPCUrlRequest.make(identifier: identifier, isUrl: true, resolver: resolver)!
    }

    private func domain(_ identifier: String) -> KPRPCUrlRequest {
        KPRPCUrlRequest.make(identifier: identifier, isUrl: false, resolver: resolver)!
    }

    private func classify(_ entryUrl: String, _ request: KPRPCUrlRequest, _ method: KPRPCMatchAccuracy = .domain) -> KPRPCUrlMatch? {
        KPRPCUrlMatcher.classify(entryUrl: entryUrl, request: request, method: method, resolver: resolver)
    }

    // MARK: requests

    func testUrlRequest() {
        let r = url("HTTPS://User@WWW.Example.CO.UK:8443/Some%20Path?q=1#f")
        XCTAssertEqual(r.scheme, "https")
        XCTAssertEqual(r.host, "www.example.co.uk")
        XCTAssertEqual(r.port, 8443)
        XCTAssertEqual(r.path, "/Some%20Path")
        XCTAssertEqual(r.registrableDomain, "example.co.uk")
        XCTAssertEqual(r.originalUrl, "HTTPS://User@WWW.Example.CO.UK:8443/Some%20Path?q=1#f")
        XCTAssertTrue(r.isUrl)
    }

    func testUrlRequestWithoutHostIsSkipped() {
        for bad in ["", "example.com", "https://", "https:///path", "mailto:a@b.com", "https://a b.com", "https://x:99999"] {
            XCTAssertNil(KPRPCUrlRequest.make(identifier: bad, isUrl: true, resolver: resolver), bad)
        }
    }

    func testDomainRequest() {
        let r = domain("Www.Example.com")
        XCTAssertEqual(r.scheme, "https")
        XCTAssertEqual(r.host, "www.example.com")
        XCTAssertEqual(r.path, "")
        XCTAssertEqual(r.registrableDomain, "example.com")
        XCTAssertFalse(r.isUrl)
        XCTAssertNil(r.originalUrl)

        let withScheme = domain("http://Example.com:81/path")
        XCTAssertEqual(withScheme.scheme, "https")
        XCTAssertEqual(withScheme.host, "example.com")
        XCTAssertEqual(withScheme.port, 81)
        XCTAssertEqual(withScheme.path, "")
        XCTAssertEqual(domain("example.com:8080").port, 8080)
    }

    func testUnparseableDomainIdentifierKeepsLowercasedHost() {
        let r = domain("My App/Thing")
        XCTAssertEqual(r.host, "my app/thing")
        XCTAssertNil(r.registrableDomain)
        XCTAssertNil(r.port)
        let empty = domain("")
        XCTAssertEqual(empty.host, "")
        XCTAssertNil(empty.registrableDomain)
    }

    func testIpRequestsHaveNoRegistrableDomain() {
        XCTAssertNil(url("https://1.2.3.4/").registrableDomain)
        XCTAssertNil(url("https://[2001:DB8::1]:8443/").registrableDomain)
        XCTAssertEqual(url("https://[2001:DB8::1]:8443/").host, "2001:db8::1")
        XCTAssertEqual(url("https://[2001:DB8::1]:8443/").port, 8443)
        XCTAssertNil(domain("1.2.3.4").registrableDomain)
        XCTAssertNil(domain("[::1]").registrableDomain)
        XCTAssertEqual(domain("[::1]").host, "::1")
        XCTAssertEqual(domain("::1").host, "::1")
        XCTAssertNil(domain("::1").registrableDomain)
        XCTAssertEqual(domain("https://[::1]:3000").port, 3000)
        // Not an IPv4 address, so it is a name.
        XCTAssertEqual(domain("1.2.3").registrableDomain, "2.3")
        XCTAssertEqual(resolver.registrableDomain("1.2.3.4"), "3.4")
    }

    // MARK: classification (from the Dart tests)

    func testDomainAndHostname() {
        let r = url("https://www.test.com")
        XCTAssertNotNil(classify("https://www.test.com", r))
        XCTAssertNil(classify("https://www.test.com", url("https://www.test2.com")))
        XCTAssertEqual(classify("https://www.test.com", url("https://www2.test.com")), .domain)
        XCTAssertEqual(classify("https://www.test.com", r, .hostname), .host)
        XCTAssertNil(classify("https://www.test.com", url("https://www2.test.com"), .hostname))
        XCTAssertNil(classify("https://www.test.com", url("https://www.test2.com"), .hostname))
        XCTAssertEqual(classify("https://login.bank.com", url("https://www.bank.com")), .domain)
        XCTAssertNil(classify("https://login.bank.com", url("https://www.bank.com"), .hostname))
        XCTAssertNil(classify("https://login.bank.com", url("https://www.bank.com"), .exact))
    }

    func testSameHostIsAHostMatchForEveryMethod() {
        for method in [KPRPCMatchAccuracy.domain, .hostname, .exact] {
            XCTAssertEqual(classify("https://www.bank.com", url("https://www.bank.com"), method), .host)
            XCTAssertEqual(classify("https://www.bank.com", domain("www.bank.com"), method), .host)
        }
    }

    func testSchemeRule() {
        for method in [KPRPCMatchAccuracy.domain, .hostname] {
            XCTAssertNotNil(classify("http://www.test.com", url("https://www.test.com"), method))
            XCTAssertNil(classify("https://www.test.com", url("http://www.test.com"), method))
            XCTAssertNotNil(classify("http://www.test.com", url("http://www.test.com"), method))
            // No scheme in the entry is not https.
            XCTAssertNotNil(classify("www.test.com", url("http://www.test.com"), method))
        }
        // A domain request is https.
        XCTAssertNotNil(classify("http://www.test.com", domain("www.test.com")))
        XCTAssertNil(classify("http://www.test.com", url("https://www.test.com"), .exact))
        XCTAssertNil(classify("https://www.test.com", url("http://www.test.com"), .exact))
        XCTAssertNotNil(classify("www.test.com", url("http://www.test.com"), .exact))
        XCTAssertNotNil(classify("www.test.com", url("https://www.test.com"), .exact))
        XCTAssertNotNil(classify("http://www.test.com", url("http://www.test.com"), .exact))
    }

    func testPortsAreIgnored() {
        XCTAssertEqual(classify("https://www.test.com:1234", url("https://www.test.com")), .host)
        XCTAssertEqual(classify("https://www.test.com", url("https://www.test.com:99")), .host)
        XCTAssertEqual(classify("https://www.test.com:1234", url("https://www.test.com:99"), .exact), .host)
        XCTAssertEqual(classify("https://1.2.3.4:1234", url("https://1.2.3.4")), .host)
        XCTAssertEqual(classify("https://[FEDC:BA98:7654:3210:FEDC:BA98:7654:3210]:1234", url("https://[fedc:ba98:7654:3210:fedc:ba98:7654:3210]")), .host)
    }

    func testPathsDoNotAffectDomainOrHostname() {
        XCTAssertEqual(classify("https://www.test.com/path", url("https://www.test.com/other")), .host)
        XCTAssertEqual(classify("https://www.test.com/path", url("https://www.test.com"), .hostname), .host)
        XCTAssertEqual(classify("https://localmachine/path", url("https://localmachine")), .host)
        XCTAssertEqual(classify("https://localmachine/path", url("https://localmachine"), .hostname), .host)
    }

    func testNeverSubstring() {
        for method in [KPRPCMatchAccuracy.domain, .hostname, .exact] {
            XCTAssertNil(classify("https://bank.com", url("https://evilbank.com"), method))
            XCTAssertNil(classify("https://bank.com", url("https://bank.com.evil.net"), method))
            XCTAssertNil(classify("https://evilbank.com", url("https://bank.com"), method))
            XCTAssertNil(classify("https://bank.com.evil.net", url("https://bank.com"), method))
        }
        XCTAssertNil(classify("https://www.bank.com", url("https://notwww.bank.com"), .hostname))
        XCTAssertNil(classify("https://bank.com", domain("evilbank.com")))
        XCTAssertNil(classify("https://bank.com", domain("bank.com.evil.net")))
    }

    func testCaseInsensitive() {
        XCTAssertEqual(classify("https://BANK.com", url("https://bank.com")), .host)
        XCTAssertEqual(classify("https://bank.com", url("https://BANK.com")), .host)
        XCTAssertEqual(classify("https://WWW.bank.com", url("https://www.bank.com"), .hostname), .host)
        XCTAssertEqual(classify("https://LOGIN.BANK.com", url("https://www.bank.com")), .domain)
    }

    func testEntryUrlTrimmedAndInvalidNeverMatches() {
        XCTAssertEqual(classify("  https://bank.com \n", url("https://bank.com")), .host)
        for bad in ["", "   ", "ftp://bank.com", "javascript:alert(1)", "mailto:a@bank.com", "https://", "https://bank .com", "file:///bank.com", "https://bank.com:abc"] {
            XCTAssertNil(classify(bad, url("https://bank.com")), bad)
            XCTAssertNil(classify(bad, url("https://bank.com"), .exact), bad)
        }
    }

    func testEntryUrlWithoutSchemeAndWithPort() {
        XCTAssertEqual(classify("bank.com", url("https://bank.com")), .host)
        XCTAssertEqual(classify("bank.com:8080/login", url("https://bank.com")), .host)
        XCTAssertEqual(classify("login.bank.com", url("https://www.bank.com")), .domain)
    }

    func testRequestWithoutRegistrableDomainMatchesByHostOnly() {
        let local = url("https://localmachine/x")
        XCTAssertNil(local.registrableDomain)
        XCTAssertEqual(classify("https://localmachine/y", local), .host)
        XCTAssertNil(classify("https://other.localmachine", local))
        XCTAssertNil(classify("https://www.localmachine.com", local))
    }

    func testEntryWithoutRegistrableDomainUsesItsHost() {
        // The stand-in gives nothing for single-label hosts.
        XCTAssertNil(classify("https://localmachine", url("https://www.localmachine")))
        XCTAssertNil(classify("https://example.com", url("https://www.localmachine")))
        let co = url("https://co.uk")
        XCTAssertNil(co.registrableDomain)
        XCTAssertEqual(classify("https://co.uk", co), .host)
    }

    func testIpAddressesOnlyMatchExactly() {
        for method in [KPRPCMatchAccuracy.domain, .hostname, .exact] {
            XCTAssertEqual(classify("https://1.2.3.4", url("https://1.2.3.4"), method), .host)
            XCTAssertNil(classify("https://5.2.3.4", url("https://1.2.3.4"), method))
            XCTAssertNil(classify("https://1.2.3.4", url("https://5.2.3.4"), method))
            XCTAssertNil(classify("https://5.2.3.4", domain("1.2.3.4"), method))
        }
        // An IP entry against a name whose domain is "3.4".
        XCTAssertNil(classify("https://1.2.3.4", url("https://www.3.4")))
        XCTAssertNil(classify("https://www.3.4", url("https://1.2.3.4")))
        XCTAssertEqual(classify("https://[2001:db8::1]:8080", url("https://[2001:DB8::1]")), .host)
        XCTAssertNil(classify("https://[2001:db8::2]", url("https://[2001:db8::1]")))
        XCTAssertEqual(classify("https://[2001:db8::1]", domain("2001:db8::1")), .host)
    }

    // MARK: exact paths

    func testExactPaths() {
        let r = url("https://www.test.com/login?x=1#frag")
        XCTAssertEqual(classify("https://www.test.com/login", r, .exact), .host)
        XCTAssertEqual(classify("https://www.test.com/login?y=2#z", r, .exact), .host)
        XCTAssertEqual(classify("www.test.com/login", r, .exact), .host)
        XCTAssertNil(classify("https://www.test.com", r, .exact))
        XCTAssertNil(classify("https://www.test.com/", r, .exact))
        XCTAssertNil(classify("https://www.test.com/Login", r, .exact))
        XCTAssertNil(classify("https://www.test.com/login/", r, .exact))
        XCTAssertNil(classify("https://other.test.com/login", r, .exact))

        let root = url("https://www.test.com/")
        XCTAssertEqual(classify("https://www.test.com", root, .exact), .host)
        XCTAssertEqual(classify("https://www.test.com/", root, .exact), .host)
        XCTAssertEqual(classify("https://www.test.com/?a=b", root, .exact), .host)
        XCTAssertNil(classify("https://www.test.com/login", root, .exact))

        let encoded = url("https://www.test.com/a%20b/%C3%A9")
        XCTAssertEqual(classify("https://www.test.com/a%20b/%C3%A9", encoded, .exact), .host)
        XCTAssertEqual(classify("https://www.test.com/a b/é", encoded, .exact), .host)
        XCTAssertNil(classify("https://www.test.com/a%20B/%C3%A9", encoded, .exact))
    }

    func testExactWithUrlWithoutPathComparesSchemeAndHost() {
        let r = url("https://www.test.com")
        XCTAssertEqual(r.path, "")
        XCTAssertEqual(classify("https://www.test.com/anything", r, .exact), .host)
        XCTAssertEqual(classify("www.test.com", r, .exact), .host)
        XCTAssertNil(classify("http://www.test.com", r, .exact))
        XCTAssertNil(classify("https://login.test.com", r, .exact))
    }

    func testExactWithDomainRequestIsHostname() {
        let r = domain("www.test.com")
        XCTAssertEqual(classify("https://www.test.com/path", r, .exact), .host)
        XCTAssertEqual(classify("http://www.test.com/path", r, .exact), .host)
        XCTAssertNil(classify("https://login.test.com", r, .exact))
    }

    // MARK: method resolution and priority

    private func settings(_ method: KPRPCMatchAccuracy = .domain, _ overrides: [String: KPRPCMatchAccuracy] = [:]) -> KPRPCDatabaseSettings {
        KPRPCDatabaseSettings(defaultMatchAccuracy: method, matchAccuracyOverrides: overrides)
    }

    private func entry(url: String = "https://login.bank.com", v2: String? = nil, v1: String? = nil) -> Entry2 {
        let entry = Entry2(database: nil)
        entry.rawURL = url
        if let v2 = v2 {
            entry.customData[KPRPCEntryConfig.customDataKey] = CustomData2.Item(value: v2, lastModificationTime: nil)
        }
        if let v1 = v1 {
            entry.setField(name: KPRPCEntryConfig.customDataKey, value: v1, isProtected: true)
        }
        return entry
    }

    private func priority(_ entry: Entry2, _ requests: [KPRPCUrlRequest], _ settings: KPRPCDatabaseSettings) -> Int {
        KPRPCUrlMatcher.priority(for: entry, requests: requests, settings: settings, resolver: resolver).priority
    }

    private func v2(method: String?) -> String {
        let matcher = method.map { #"{"matcherType":"Url","urlMatchMethod":"\#($0)"}"# } ?? #"{"matcherType":"Url"}"#
        return #"{"version":2,"matcherConfigs":[\#(matcher)]}"#
    }

    /// default x override x entry method x kind of configuration. The request (www.bank.com) matches the entry URL
    /// (login.bank.com) by domain only, so a match means the resolved method is Domain.
    func testMethodResolutionTable() {
        let request = url("https://www.bank.com")
        let methods: [KPRPCMatchAccuracy] = [.domain, .hostname, .exact]
        let defaults: [KPRPCMatchAccuracy] = methods
        let overrides: [KPRPCMatchAccuracy?] = [nil] + methods.map { Optional($0) }
        // (name, entry, entry's own method, or nil for use the default)
        var entries: [(String, Entry2, KPRPCMatchAccuracy?)] = [
            ("no config", entry(), nil),
            ("unreadable v2 and v1", entry(v2: "{", v1: "["), nil),
            ("v2 absent", entry(v2: v2(method: nil)), .domain),
            ("v2 explicit Domain", entry(v2: v2(method: "Domain")), .domain),
            ("v2 Hostname", entry(v2: v2(method: "Hostname")), .hostname),
            ("v2 Exact", entry(v2: v2(method: "Exact")), .exact),
            ("v2 unknown", entry(v2: v2(method: "Sideways")), .domain),
            ("v1 plain", entry(v1: #"{"altURLs":[]}"#), .domain),
            ("v1 blockDomainOnlyMatch", entry(v1: #"{"blockDomainOnlyMatch":true}"#), .hostname),
            ("v1 blockHostnameOnlyMatch", entry(v1: #"{"blockHostnameOnlyMatch":true}"#), .exact),
            ("v2 unreadable, v1 used", entry(v2: "{", v1: #"{"blockDomainOnlyMatch":true}"#), .hostname),
            ("v2 beats v1", entry(v2: v2(method: "Domain"), v1: #"{"blockDomainOnlyMatch":true}"#), .domain),
        ]
        entries.append(("v1 both flags", entry(v1: #"{"blockDomainOnlyMatch":true,"blockHostnameOnlyMatch":true}"#), .exact))
        var checked = 0
        for defaultMethod in defaults {
            for override in overrides {
                for (name, e, own) in entries {
                    let db = settings(defaultMethod, override.map { ["bank.com": $0] } ?? [:])
                    let expected = override ?? own ?? defaultMethod
                    let config = KPRPCEntryConfig.forEntry(e)
                    XCTAssertEqual(KPRPCUrlMatcher.method(for: config, request: request, settings: db), expected, name)
                    XCTAssertEqual(priority(e, [request], db), expected == .domain ? 2 : 0, "\(name) \(defaultMethod) \(String(describing: override))")
                    checked += 1
                }
            }
        }
        XCTAssertEqual(checked, 3 * 4 * entries.count)
    }

    func testOverrideAppliesOnlyToTheRequestsOwnDomain() {
        let db = settings(.domain, ["bank.com": .exact])
        let e = entry()
        XCTAssertEqual(priority(e, [url("https://www.bank.com")], db), 0)
        XCTAssertEqual(priority(e, [url("https://www.other.com")], db), 0)
        let other = entry(url: "https://login.other.com")
        XCTAssertEqual(priority(other, [url("https://www.other.com")], db), 2)
        // Domain request with no registrable domain never gets an override.
        let local = entry(url: "https://localmachine")
        XCTAssertEqual(priority(local, [domain("localmachine")], settings(.domain, ["localmachine": .exact])), 1)
    }

    func testPrioritiesWithSeveralRequests() {
        let a = url("https://www.one.com")
        let b = url("https://www.two.com")
        let c = url("https://app.three.com/x")
        let db = settings()
        XCTAssertEqual(priority(entry(url: "https://www.one.com"), [a, b, c], db), 1)
        XCTAssertEqual(priority(entry(url: "https://login.one.com"), [a, b, c], db), 2)
        XCTAssertEqual(priority(entry(url: "https://www.two.com"), [a, b, c], db), 3)
        XCTAssertEqual(priority(entry(url: "https://login.two.com"), [a, b, c], db), 4)
        XCTAssertEqual(priority(entry(url: "https://app.three.com"), [a, b, c], db), 5)
        XCTAssertEqual(priority(entry(url: "https://x.three.com"), [a, b, c], db), 6)
        XCTAssertEqual(priority(entry(url: "https://www.four.com"), [a, b, c], db), 0)
        XCTAssertEqual(priority(entry(url: ""), [a, b, c], db), 1000)
        XCTAssertEqual(priority(entry(url: "ftp://www.one.com"), [a], db), 1000)
        XCTAssertEqual(priority(entry(url: "https://www.one.com"), [], db), 0)
        // Earlier request wins even through a weaker match, and any of the entry's URLs counts.
        let alt = entry(url: "https://login.one.com", v2: #"{"altUrls":["https://www.two.com"]}"#)
        XCTAssertEqual(priority(alt, [a, b], db), 2)
        let altHost = entry(url: "https://www.four.com", v2: #"{"altUrls":["https://login.one.com","https://www.two.com"]}"#)
        XCTAssertEqual(priority(altHost, [b, a], db), 1)
        XCTAssertEqual(priority(altHost, [a, b], db), 2)
    }

    func testPriorityUsesEachRequestsOwnMethod() {
        let db = settings(.domain, ["two.com": .hostname])
        let e = entry(url: "https://login.two.com", v2: #"{"altUrls":["https://login.one.com"]}"#)
        XCTAssertEqual(priority(e, [url("https://www.two.com"), url("https://www.one.com")], db), 4)
        XCTAssertEqual(priority(e, [url("https://www.two.com")], db), 0)
    }

    func testServer() {
        let a = url("https://www.one.com")
        let b = url("https://www.two.com")
        func server(_ e: Entry2, _ requests: [KPRPCUrlRequest]) -> String {
            KPRPCUrlMatcher.priority(for: e, requests: requests, settings: settings(), resolver: resolver).server
        }
        XCTAssertEqual(server(entry(url: "https://www.two.com"), [a, b]), "www.two.com")
        XCTAssertEqual(server(entry(url: "https://login.two.com"), [a, b]), "two.com")
        XCTAssertEqual(server(entry(url: "https://Login.Four.com"), [a, b]), "login.four.com")
        XCTAssertEqual(server(entry(url: ""), [a, b]), "")
    }

    func testIpEntryNeverMatchesViaStubDomain() {
        let db = settings()
        XCTAssertEqual(priority(entry(url: "https://1.2.3.4"), [url("https://5.2.3.4")], db), 0)
        XCTAssertEqual(priority(entry(url: "https://1.2.3.4"), [url("https://1.2.3.4")], db), 1)
        XCTAssertEqual(priority(entry(url: "https://1.2.3.4"), [domain("1.2.3.4")], db), 1)
    }

    func testEvilBankPriorities() {
        let e = entry(url: "https://bank.com")
        for method in [KPRPCMatchAccuracy.domain, .hostname, .exact] {
            let db = settings(method)
            XCTAssertEqual(priority(e, [url("https://evilbank.com")], db), 0)
            XCTAssertEqual(priority(e, [url("https://bank.com.evil.net")], db), 0)
            XCTAssertEqual(priority(e, [url("https://bank.com")], db), 1)
        }
    }

    // MARK: blocked URLs

    func testBlockedUrls() {
        let db = settings()
        func config(_ method: String) -> String {
            #"{"matcherConfigs":[{"matcherType":"Url","urlMatchMethod":"\#(method)"}],"altUrls":["https://www.bank.com"],"blockedUrls":["https://bank.com.evil.net","https://admin.bank.com"]}"#
        }
        let hostname = entry(url: "https://bank.com", v2: config("Hostname"))
        XCTAssertEqual(priority(hostname, [url("https://www.bank.com")], db), 1)
        XCTAssertEqual(priority(hostname, [url("https://bank.com")], db), 1)
        XCTAssertEqual(priority(hostname, [url("https://admin.bank.com")], db), 0)
        XCTAssertEqual(priority(hostname, [url("https://bank.com.evil.net")], db), 0)
        // Blocked by any request, whatever its position.
        XCTAssertEqual(priority(hostname, [url("https://www.bank.com"), url("https://admin.bank.com")], db), 0)
        XCTAssertEqual(priority(hostname, [url("https://admin.bank.com"), url("https://www.bank.com")], db), 0)

        // Under Domain a block matches the whole domain.
        let domainEntry = entry(url: "https://bank.com", v2: config("Domain"))
        XCTAssertEqual(priority(domainEntry, [url("https://www.bank.com")], db), 0)
        XCTAssertEqual(priority(domainEntry, [url("https://bank.com")], db), 0)

        // Each request's own method decides: the override turns the block into a domain-wide one for bank.com only.
        let plain = entry(url: "https://www.bank.com", v2: #"{"blockedUrls":["https://admin.bank.com"],"matcherConfigs":[{"matcherType":"Url","urlMatchMethod":"Hostname"}]}"#)
        XCTAssertEqual(priority(plain, [url("https://www.bank.com")], settings(.domain)), 1)
        XCTAssertEqual(priority(plain, [url("https://www.bank.com")], settings(.domain, ["bank.com": .domain])), 0)
        XCTAssertEqual(priority(plain, [url("https://www.bank.com")], settings(.domain, ["other.com": .domain])), 1)
    }

    func testBlockedNoSubstring() {
        let e = entry(url: "https://bank.com", v2: #"{"blockedUrls":["https://bank.com.evil.net","evilbank.com"]}"#)
        XCTAssertEqual(priority(e, [url("https://bank.com")], settings()), 1)
        XCTAssertEqual(priority(e, [url("https://evil.net")], settings()), 0)
    }

    func testBlockedV1AndUnusableUrls() {
        let v1 = entry(url: "https://bank.com", v1: #"{"blockedURLs":["https://bank.com"]}"#)
        XCTAssertEqual(priority(v1, [url("https://bank.com")], settings()), 0)
        let noUrl = entry(url: "", v2: #"{"blockedUrls":["https://bank.com"]}"#)
        XCTAssertEqual(priority(noUrl, [url("https://bank.com")], settings()), 1000)
        // Entries with blocked URLs that cannot be used block nothing.
        let junk = entry(url: "https://bank.com", v2: #"{"blockedUrls":["","ftp://bank.com","not a url"]}"#)
        XCTAssertEqual(priority(junk, [url("https://bank.com")], settings()), 1)
    }

    func testBlockedEntryIsNotChangedWhenUrlAdded() {
        let blocked = #"{"altUrls":[],"blockedUrls":["https://www.bank.com"]}"#
        let e = entry(url: "https://other.com", v2: blocked)
        let before = e.customData[KPRPCEntryConfig.customDataKey]?.value
        XCTAssertFalse(e.addKeeUrl(for: [url("https://www.bank.com")], settings: settings(), resolver: resolver))
        XCTAssertEqual(e.customData[KPRPCEntryConfig.customDataKey]?.value, before)
        // Blocked by a later request only.
        XCTAssertFalse(e.addKeeUrl(for: [url("https://login.bank.com"), url("https://www.bank.com")], settings: settings(), resolver: resolver))
        XCTAssertEqual(e.customData[KPRPCEntryConfig.customDataKey]?.value, before)
        // Not blocked.
        XCTAssertTrue(e.addKeeUrl(for: [url("https://www.good.com")], settings: settings(), resolver: resolver))
        XCTAssertEqual(KPRPCEntryConfig.forEntry(e).altUrls, ["https://www.good.com"])
        // Blocked when no entry URL is left to match, and also for an entry with no URL at all.
        let empty = entry(url: "", v2: blocked)
        XCTAssertFalse(empty.addKeeUrl(for: [url("https://www.bank.com")], settings: settings(), resolver: resolver))
        XCTAssertEqual(empty.rawURL, "")
    }

    // MARK: saving

    func testAddKeeUrlForRequests() {
        let e = Entry2(database: nil)
        XCTAssertTrue(e.addKeeUrl(for: [url("http://www.bank.com:8080/x"), url("https://other.com")], settings: settings(), resolver: resolver))
        XCTAssertEqual(e.rawURL, "http://www.bank.com")
        XCTAssertFalse(e.addKeeUrl(for: [url("http://www.bank.com")], settings: settings(), resolver: resolver))
        XCTAssertFalse(e.addKeeUrl(for: [], settings: settings(), resolver: resolver))
        XCTAssertFalse(e.addKeeUrl(for: [url("ftp://x.com")], settings: settings(), resolver: resolver))

        // A new entry uses the database default and overrides.
        let exact = Entry2(database: nil)
        XCTAssertTrue(exact.addKeeUrl(for: [url("https://www.bank.com/login?x=1")], settings: settings(.exact), resolver: resolver))
        XCTAssertEqual(exact.rawURL, "https://www.bank.com/login?x=1")
        let overridden = Entry2(database: nil)
        XCTAssertTrue(overridden.addKeeUrl(for: [url("https://www.bank.com:444/login")], settings: settings(.exact, ["bank.com": .hostname]), resolver: resolver))
        XCTAssertEqual(overridden.rawURL, "https://www.bank.com:444")

        // An existing entry uses its own method.
        let hostnameEntry = entry(url: "https://x.com", v2: v2(method: "Hostname"))
        XCTAssertTrue(hostnameEntry.addKeeUrl(for: [url("http://www.bank.com:81")], settings: settings(.exact), resolver: resolver))
        XCTAssertEqual(KPRPCEntryConfig.forEntry(hostnameEntry).altUrls, ["http://www.bank.com:81"])
    }

    func testUrlToSave() {
        XCTAssertEqual(KPRPCUrlMatcher.urlToSave(for: url("https://www.bank.com:8443/a?b#c"), method: .domain, resolver: resolver), "https://www.bank.com")
        XCTAssertEqual(KPRPCUrlMatcher.urlToSave(for: url("http://www.bank.com:8080/a"), method: .hostname, resolver: resolver), "http://www.bank.com:8080")
        XCTAssertEqual(KPRPCUrlMatcher.urlToSave(for: url("https://www.bank.com:443/a"), method: .hostname, resolver: resolver), "https://www.bank.com")
        XCTAssertEqual(KPRPCUrlMatcher.urlToSave(for: url("http://www.bank.com:80/a"), method: .hostname, resolver: resolver), "http://www.bank.com")
        XCTAssertEqual(KPRPCUrlMatcher.urlToSave(for: url("http://www.bank.com:443/a"), method: .hostname, resolver: resolver), "http://www.bank.com:443")
        XCTAssertEqual(KPRPCUrlMatcher.urlToSave(for: url("https://www.bank.com:8443/a?b"), method: .exact, resolver: resolver), "https://www.bank.com:8443/a?b")
        XCTAssertEqual(KPRPCUrlMatcher.urlToSave(for: domain("www.bank.com"), method: .exact, resolver: resolver), "https://www.bank.com")
        XCTAssertEqual(KPRPCUrlMatcher.urlToSave(for: domain("www.bank.com:99"), method: .hostname, resolver: resolver), "https://www.bank.com:99")
        XCTAssertEqual(KPRPCUrlMatcher.urlToSave(for: url("https://[2001:db8::1]:99/p"), method: .domain, resolver: resolver), "https://[2001:db8::1]")
        XCTAssertEqual(KPRPCUrlMatcher.urlToSave(for: url("https://[2001:db8::1]:99/p"), method: .hostname, resolver: resolver), "https://[2001:db8::1]:99")
        XCTAssertNil(KPRPCUrlMatcher.urlToSave(for: url("ftp://www.bank.com"), method: .domain, resolver: resolver))
        XCTAssertNil(KPRPCUrlMatcher.urlToSave(for: url("myapp://thing"), method: .exact, resolver: resolver))
        XCTAssertNil(KPRPCUrlMatcher.urlToSave(for: domain("My App/Thing"), method: .domain, resolver: resolver))
        XCTAssertNil(KPRPCUrlMatcher.urlToSave(for: domain(""), method: .domain, resolver: resolver))
    }

    func testSavedUrlMatchesItsRequest() {
        let hosts = ["www.bank.com", "1.2.3.4", "2001:db8::1", "localmachine"]
        var checked = 0
        for method in [KPRPCMatchAccuracy.domain, .hostname, .exact] {
            for scheme in ["http", "https"] {
                for port in ["", ":8080", ":80", ":443"] {
                    for host in hosts {
                        let bracketed = host.contains(":") ? "[\(host)]" : host
                        for path in ["", "/", "/login?a=b#c"] {
                            let identifier = "\(scheme)://\(bracketed)\(port)\(path)"
                            let request = url(identifier)
                            let saved = KPRPCUrlMatcher.urlToSave(for: request, method: method, resolver: resolver)
                            XCTAssertNotNil(saved, identifier)
                            XCTAssertNotNil(classify(saved ?? "", request, method), "\(identifier) \(method)")
                            checked += 1
                        }
                        // The same site as a domain identifier.
                        let asDomain = domain("\(bracketed)\(port)")
                        let saved = KPRPCUrlMatcher.urlToSave(for: asDomain, method: method, resolver: resolver)
                        XCTAssertNotNil(classify(saved ?? "", asDomain, method), "domain \(bracketed)\(port) \(method)")
                        checked += 1
                    }
                }
            }
        }
        XCTAssertEqual(checked, 3 * 2 * 4 * 4 * 4)
    }

    // MARK: unicode hosts

    func testUnicodeHostsAreNormalisedToPunycode() {
        let punycode = resolver.asciiHost("münchen.de")!
        XCTAssertNotEqual(punycode, "münchen.de")
        let request = url("https://MÜNCHEN.de/x")
        XCTAssertEqual(request.host, punycode)
        XCTAssertEqual(request.registrableDomain, punycode)
        XCTAssertEqual(domain("München.DE").host, punycode)
        XCTAssertEqual(KPRPCParsedUrl.parse("https://www.münchen.de", resolver: resolver)?.host, "www." + punycode)
        // Already ASCII hosts are not converted.
        var calls = 0
        let counting = KPRPCHostResolver(asciiHost: { calls += 1; return $0 }, registrableDomain: { _ in nil })
        _ = KPRPCParsedUrl.parse("https://www.example.com", resolver: counting)
        _ = KPRPCParsedUrl.parse("https://[::1]/", resolver: counting)
        XCTAssertEqual(calls, 0)
        // A host that cannot be converted stays lowercase.
        let failing = KPRPCHostResolver(asciiHost: { _ in nil }, registrableDomain: { _ in nil })
        XCTAssertEqual(KPRPCParsedUrl.parse("https://MÜNCHEN.de", resolver: failing)?.host, "münchen.de")
    }

    func testUnicodeEntryAndPunycodeRequestMatchInBothDirections() {
        let punycode = resolver.asciiHost("münchen.de")!
        for method in [KPRPCMatchAccuracy.domain, .hostname, .exact] {
            XCTAssertEqual(classify("https://münchen.de", url("https://\(punycode)"), method), .host, "\(method)")
            XCTAssertEqual(classify("https://\(punycode)", url("https://münchen.de"), method), .host, "\(method)")
            XCTAssertEqual(classify("https://München.de/x", url("https://MÜNCHEN.de/x"), method), .host, "\(method)")
            XCTAssertEqual(classify("https://münchen.de", domain("münchen.de"), method), .host, "\(method)")
            XCTAssertNil(classify("https://münchen.de", url("https://muenchen.de"), method), "\(method)")
        }
        XCTAssertEqual(classify("https://www.münchen.de", url("https://\(punycode)")), .domain)
        XCTAssertEqual(priority(entry(url: "https://münchen.de"), [url("https://\(punycode)")], settings(.hostname)), 1)
    }

    func testBlockedUnicodeUrl() {
        let punycode = resolver.asciiHost("münchen.de")!
        let e = entry(url: "https://\(punycode)", v2: #"{"blockedUrls":["https://MÜNCHEN.de"]}"#)
        XCTAssertEqual(priority(e, [url("https://\(punycode)")], settings()), 0)
        let other = entry(url: "https://\(punycode)", v2: #"{"blockedUrls":["https://muenchen.de"]}"#)
        XCTAssertEqual(priority(other, [url("https://\(punycode)")], settings()), 1)
        XCTAssertFalse(e.addKeeUrl(for: [url("https://\(punycode)")], settings: settings(), resolver: resolver))
    }

    func testSavingUsesPunycodeHost() {
        let punycode = resolver.asciiHost("münchen.de")!
        let request = url("https://MÜNCHEN.de:81/p")
        XCTAssertEqual(KPRPCUrlMatcher.urlToSave(for: request, method: .domain, resolver: resolver), "https://\(punycode)")
        XCTAssertEqual(KPRPCUrlMatcher.urlToSave(for: request, method: .hostname, resolver: resolver), "https://\(punycode):81")
        XCTAssertEqual(KPRPCUrlMatcher.urlToSave(for: domain("münchen.de"), method: .exact, resolver: resolver), "https://\(punycode)")
        for method in [KPRPCMatchAccuracy.domain, .hostname, .exact] {
            let saved = KPRPCUrlMatcher.urlToSave(for: request, method: method, resolver: resolver)
            XCTAssertNotNil(classify(saved ?? "", request, method))
        }
    }

    func testOverrideKeysAreNormalised() {
        let punycode = resolver.asciiHost("münchen.de")!
        let raw = settings(.domain, ["münchen.de": .exact, "bank.com": .hostname])
        let fixed = raw.normalised(resolver)
        XCTAssertEqual(fixed.matchAccuracyOverrides, [punycode: .exact, "bank.com": .hostname])
        let config = KPRPCEntryConfig.unconfigured
        XCTAssertEqual(KPRPCUrlMatcher.method(for: config, request: url("https://\(punycode)"), settings: fixed), .exact)
    }

    // MARK: new configurations keep the database default

    func testAddingUrlKeepsDatabaseDefault() {
        for defaultMethod in [KPRPCMatchAccuracy.domain, .hostname, .exact] {
            for override in [nil, KPRPCMatchAccuracy.domain, .hostname, .exact] {
                let db = settings(defaultMethod, override.map { ["bank.com": $0] } ?? [:])
                let request = url("https://www.bank.com")
                let other = url("https://www.other.com")
                let e = Entry2(database: nil)
                e.rawURL = "https://main.example"
                XCTAssertEqual(KPRPCUrlMatcher.method(for: KPRPCEntryConfig.forEntry(e), request: other, settings: db), defaultMethod)
                XCTAssertTrue(e.addKeeUrl(for: [request], settings: db, resolver: resolver))
                let config = KPRPCEntryConfig.forEntry(e)
                // The stored method is the default, never the override, and the others are unaffected by it.
                XCTAssertEqual(config.urlMatchMethod, defaultMethod, "\(defaultMethod) \(String(describing: override))")
                XCTAssertEqual(KPRPCUrlMatcher.method(for: config, request: other, settings: db), defaultMethod)
                XCTAssertEqual(KPRPCUrlMatcher.method(for: config, request: request, settings: db), override ?? defaultMethod)
                let stored = e.customData[KPRPCEntryConfig.customDataKey]?.value ?? ""
                XCTAssertEqual(stored.contains("urlMatchMethod"), defaultMethod != .domain)
            }
        }
    }

    // MARK: hidden implementation details

    func testParsedUrlHandlesBracketsTheSameEverywhere() {
        let parsed = KPRPCParsedUrl.parse("https://[::1]:8080/p", resolver: resolver)
        XCTAssertEqual(parsed?.host, "::1")
        XCTAssertEqual(parsed?.port, 8080)
        XCTAssertEqual(parsed?.isIp, true)
        XCTAssertNil(KPRPCParsedUrl.parse("https://[::1/p", resolver: resolver))
        XCTAssertNil(KPRPCParsedUrl.parse("https://[not-ip]/p", resolver: resolver))
        XCTAssertNil(KPRPCParsedUrl.parse("https://[::1]x/p", resolver: resolver))
        XCTAssertEqual(KPRPCParsedUrl.parse("https://user:pw@host.example:1/p", resolver: resolver)?.host, "host.example")
        XCTAssertEqual(KPRPCParsedUrl.parse("example.com/a://b", resolver: resolver)?.host, "example.com")
        XCTAssertEqual(KPRPCParsedUrl.parse("HTTP://Example.com", resolver: resolver)?.scheme, "http")
        XCTAssertTrue(KPRPCParsedUrl.isIpAddress("[::1]"))
        XCTAssertTrue(KPRPCParsedUrl.isIpAddress("::1"))
        XCTAssertTrue(KPRPCParsedUrl.isIpAddress("1.2.3.4"))
        XCTAssertFalse(KPRPCParsedUrl.isIpAddress("1.2.3"))
        XCTAssertFalse(KPRPCParsedUrl.isIpAddress("256.1.1.1"))
    }
}
