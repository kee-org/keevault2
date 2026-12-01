import XCTest
@testable import KdbxSwift

final class KPRPCEntryConfigEditorTests: XCTestCase {
    private let key = KPRPCEntryConfig.customDataKey

    private func entry(v2: String? = nil, v1: String? = nil, rawURL: String = "") -> Entry2 {
        let entry = Entry2(database: nil)
        entry.rawURL = rawURL
        if let v2 = v2 {
            entry.customData[key] = CustomData2.Item(value: v2, lastModificationTime: nil)
        }
        if let v1 = v1 {
            entry.setField(name: key, value: v1, isProtected: true)
        }
        return entry
    }

    private func v2(_ entry: Entry2) -> String? { entry.customData[key]?.value }
    private func v1(_ entry: Entry2) -> String? { entry.getField(key)?.value }

    private func parse(_ json: String?) -> NSDictionary {
        let data = Data((json ?? "").utf8)
        return (try? JSONSerialization.jsonObject(with: data)) as? NSDictionary ?? [:]
    }

    /// The parsed configuration without the named list.
    private func without(_ json: String?, _ list: String) -> NSDictionary {
        let map = NSMutableDictionary(dictionary: parse(json))
        map.removeObject(forKey: list)
        return map
    }

    private func list(_ json: String?, _ name: String) -> [String]? {
        parse(json)[name] as? [String]
    }

    private let v2Full = #"""
    {"version":2,"authenticationMethods":["password"],"matcherConfigs":[{"matcherType":"Url","urlMatchMethod":"Hostname","x":{"altUrls":["keep"]}}],"altUrls":["https://a.example/"],"blockedUrls":["https://b.example"],"fields":[{"page":1,"valuePath":"UserName","uuid":"u","type":"Text"}],"unknown":{"deep":[1,2.5,null,true,false,"s"],"altUrls":["nested"]},"flag":true,"off":false,"nothing":null,"int":42,"big":9223372036854775807,"neg":-9223372036854775808,"dbl":0.1,"dbl2":-2.5e-7,"text":"café ☃ 😀 a\/b"}
    """#

    // MARK: v2

    func testV2AppendsAndKeepsEverythingElse() {
        let e = entry(v2: v2Full, rawURL: "https://main.example/")
        XCTAssertTrue(e.addKeeUrl("https://new.example/", defaultMatchAccuracy: .domain))
        XCTAssertNil(v1(e))
        XCTAssertEqual(list(v2(e), "altUrls"), ["https://a.example/", "https://new.example/"])
        XCTAssertEqual(without(v2(e), "altUrls"), without(v2Full, "altUrls"))
        XCTAssertNil(e.customData[key]?.lastModificationTime)
    }

    func testNumbersAndBooleansKeepTheirTypes() {
        let e = entry(v2: v2Full)
        XCTAssertTrue(e.addKeeUrl("n.example", defaultMatchAccuracy: .domain))
        let map = parse(v2(e))
        func number(_ name: String) -> NSNumber? { map[name] as? NSNumber }
        XCTAssertEqual(CFGetTypeID(number("flag")!), CFBooleanGetTypeID())
        XCTAssertEqual(number("flag")?.boolValue, true)
        XCTAssertEqual(CFGetTypeID(number("off")!), CFBooleanGetTypeID())
        XCTAssertNotEqual(CFGetTypeID(number("int")!), CFBooleanGetTypeID())
        XCTAssertEqual(number("int")?.int64Value, 42)
        XCTAssertEqual(number("big")?.int64Value, Int64.max)
        XCTAssertEqual(number("neg")?.int64Value, Int64.min)
        XCTAssertEqual(number("dbl")?.doubleValue, 0.1)
        XCTAssertEqual(number("dbl2")?.doubleValue, -2.5e-7)
        XCTAssertTrue(map["nothing"] is NSNull)
        XCTAssertEqual(map["text"] as? String, "caf\u{e9} \u{2603} \u{1F600} a/b")
        // The text of the member values, as written.
        let text = v2(e)!
        XCTAssertTrue(text.contains(#""flag":true"#))
        XCTAssertTrue(text.contains(#""big":9223372036854775807"#))
        XCTAssertTrue(text.contains(#""neg":-9223372036854775808"#))
        XCTAssertTrue(text.contains(#""int":42"#))
    }

    func testMissingAndNullListsAreCreated() {
        for json in [#"{"version":2,"keep":1}"#, #"{"version":2,"keep":1,"altUrls":null}"#] {
            let e = entry(v2: json)
            XCTAssertTrue(e.addKeeUrl("https://x.example", defaultMatchAccuracy: .domain))
            XCTAssertEqual(list(v2(e), "altUrls"), ["https://x.example"])
            XCTAssertEqual(without(v2(e), "altUrls"), without(json, "altUrls"))
        }
        let empty = entry(v2: #"{"altUrls":[]}"#)
        XCTAssertTrue(empty.addKeeUrl("x.example", defaultMatchAccuracy: .domain))
        XCTAssertEqual(list(v2(empty), "altUrls"), ["x.example"])
    }

    func testNestedAltUrlsMemberIsNotTouched() {
        let json = #"{"extra":{"altUrls":["n"]},"matcherConfigs":[{"matcherType":"Url","altUrls":["m"]}]}"#
        let e = entry(v2: json)
        XCTAssertTrue(e.addKeeUrl("x.example", defaultMatchAccuracy: .domain))
        XCTAssertEqual(list(v2(e), "altUrls"), ["x.example"])
        XCTAssertEqual(without(v2(e), "altUrls"), without(json, "altUrls"))
    }

    func testSlashesAreNotEscaped() {
        let e = entry(v2: #"{"altUrls":[]}"#)
        XCTAssertTrue(e.addKeeUrl("https://x.example/a/b", defaultMatchAccuracy: .domain))
        XCTAssertTrue(v2(e)!.contains("https://x.example/a/b"))
        XCTAssertFalse(v2(e)!.contains("\\/"))
    }

    func testQuoteAndBackslashAreEscaped() {
        let url = #"https://x.example/a"b\c"#
        let e = entry(v2: v2Full, v1: #"{"altURLs":[],"hide":true}"#)
        XCTAssertTrue(e.addKeeUrl(url, defaultMatchAccuracy: .domain))
        XCTAssertEqual(list(v2(e), "altUrls"), ["https://a.example/", url])
        XCTAssertEqual(list(v1(e), "altURLs"), [url])
        XCTAssertEqual(KPRPCEntryConfig.parseV2(v2(e)!)?.altUrls, ["https://a.example/", url])
    }

    func testIPv6() {
        let ip = "https://[2001:db8::1]/"
        let json = #"{"altUrls":["https://[2001:db8::2]/x"],"keep":[1]}"#
        let e = entry(v2: json)
        XCTAssertTrue(e.addKeeUrl(ip, defaultMatchAccuracy: .domain))
        XCTAssertEqual(list(v2(e), "altUrls"), ["https://[2001:db8::2]/x", ip])
        XCTAssertEqual(without(v2(e), "altUrls"), without(json, "altUrls"))
        // Already there, then adding another.
        let before = v2(e)
        XCTAssertFalse(e.addKeeUrl(ip, defaultMatchAccuracy: .domain))
        XCTAssertEqual(v2(e), before)
        XCTAssertTrue(e.addKeeUrl("https://other.example", defaultMatchAccuracy: .domain))
        XCTAssertEqual(list(v2(e), "altUrls"), ["https://[2001:db8::2]/x", ip, "https://other.example"])
        // As rawURL.
        let raw = entry(v2: json, rawURL: ip)
        XCTAssertFalse(raw.addKeeUrl(ip, defaultMatchAccuracy: .domain))
        XCTAssertTrue(raw.addKeeUrl("https://other.example", defaultMatchAccuracy: .domain))
        XCTAssertEqual(list(v2(raw), "altUrls"), ["https://[2001:db8::2]/x", "https://other.example"])
    }

    func testDuplicateLeavesItemUntouched() {
        let e = entry(v2: v2Full)
        let item = e.customData[key]
        let date = Date(timeIntervalSince1970: 5)
        item?.lastModificationTime = date
        XCTAssertFalse(e.addKeeUrl("https://a.example/", defaultMatchAccuracy: .domain))
        XCTAssertTrue(e.customData[key] === item)
        XCTAssertEqual(v2(e), v2Full)
        XCTAssertEqual(item?.lastModificationTime, date)
        // Exact comparison only.
        XCTAssertTrue(e.addKeeUrl("https://A.example/", defaultMatchAccuracy: .domain))
    }

    func testDuplicateOfRawURL() {
        let e = entry(v2: v2Full, rawURL: "https://main.example/")
        XCTAssertFalse(e.addKeeUrl("https://main.example/", defaultMatchAccuracy: .domain))
        XCTAssertEqual(v2(e), v2Full)
    }

    // MARK: v1

    func testV1OnlyStaysV1Only() {
        let json = #"{"hide":true,"blockedURLs":["https://b.example"],"altURLs":["https://a.example"],"blockHostnameOnlyMatch":true,"formFieldList":[{"displayName":"x","name":"y","type":"FFTusername","id":"i","page":1,"placeholderHandling":"Default"}],"mystery":{"altURLs":["no"],"n":[1,2.5]}}"#
        let e = entry(v1: json, rawURL: "https://main.example")
        XCTAssertTrue(e.addKeeUrl("https://new.example", defaultMatchAccuracy: .domain))
        XCTAssertNil(v2(e))
        XCTAssertEqual(list(v1(e), "altURLs"), ["https://a.example", "https://new.example"])
        XCTAssertEqual(without(v1(e), "altURLs"), without(json, "altURLs"))
        XCTAssertTrue(e.getField(key)?.isProtected ?? false)
        let config = KPRPCEntryConfig.forEntry(e)
        XCTAssertTrue(config.hide)
        XCTAssertEqual(config.urlMatchMethod, .exact)
        // Duplicate: nothing changes.
        let before = v1(e)
        XCTAssertFalse(e.addKeeUrl("https://new.example", defaultMatchAccuracy: .domain))
        XCTAssertEqual(v1(e), before)
        XCTAssertNil(v2(e))
    }

    func testV1MissingListIsCreated() {
        let e = entry(v1: #"{"hide":false,"altURLs":null}"#)
        XCTAssertTrue(e.addKeeUrl("x.example", defaultMatchAccuracy: .domain))
        XCTAssertEqual(list(v1(e), "altURLs"), ["x.example"])
        XCTAssertNil(v2(e))
    }

    // MARK: both

    func testBothStoredBothUpdatedWithOwnDuplicateChecks() {
        let v2Json = #"{"altUrls":["https://x.example"],"k":1}"#
        let v1Json = #"{"altURLs":["https://y.example"],"hide":true}"#
        let e = entry(v2: v2Json, v1: v1Json)
        XCTAssertTrue(e.addKeeUrl("https://x.example", defaultMatchAccuracy: .domain))
        XCTAssertEqual(v2(e), v2Json)
        XCTAssertEqual(list(v1(e), "altURLs"), ["https://y.example", "https://x.example"])
        XCTAssertEqual(without(v1(e), "altURLs"), without(v1Json, "altURLs"))
        XCTAssertTrue(e.addKeeUrl("https://z.example", defaultMatchAccuracy: .domain))
        XCTAssertEqual(list(v2(e), "altUrls"), ["https://x.example", "https://z.example"])
        XCTAssertEqual(list(v1(e), "altURLs"), ["https://y.example", "https://x.example", "https://z.example"])
    }

    func testV2ReadableV1Corrupt() {
        let bad = "{not json"
        let e = entry(v2: #"{"altUrls":[]}"#, v1: bad)
        XCTAssertTrue(e.addKeeUrl("x.example", defaultMatchAccuracy: .domain))
        XCTAssertEqual(list(v2(e), "altUrls"), ["x.example"])
        XCTAssertEqual(v1(e), bad)
    }

    func testV1ReadableV2Corrupt() {
        for bad in ["{not json", "", #"{"altUrls":"nope"}"#] {
            let v1Json = #"{"altURLs":[],"hide":true}"#
            let e = entry(v2: bad, v1: v1Json)
            XCTAssertTrue(e.addKeeUrl("x.example", defaultMatchAccuracy: .domain))
            XCTAssertEqual(v2(e), bad)
            XCTAssertEqual(list(v1(e), "altURLs"), ["x.example"])
        }
    }

    // MARK: nothing readable

    func testBothCorrupt() {
        let e = entry(v2: "{", v1: "", rawURL: "")
        XCTAssertTrue(e.addKeeUrl("x.example", defaultMatchAccuracy: .domain))
        XCTAssertEqual(e.rawURL, "x.example")
        XCTAssertEqual(v2(e), "{")
        XCTAssertEqual(v1(e), "")

        let f = entry(v2: "{", v1: #"{"altURLs":5}"#, rawURL: "https://main.example")
        XCTAssertFalse(f.addKeeUrl("x.example", defaultMatchAccuracy: .domain))
        XCTAssertEqual(f.rawURL, "https://main.example")
        XCTAssertEqual(v2(f), "{")
        XCTAssertEqual(v1(f), #"{"altURLs":5}"#)
    }

    func testEmptyStoredStringIsNeverReplaced() {
        let e = entry(v2: "", rawURL: "https://main.example")
        XCTAssertFalse(e.addKeeUrl("x.example", defaultMatchAccuracy: .domain))
        XCTAssertEqual(v2(e), "")
        let g = entry(v1: "", rawURL: "https://main.example")
        XCTAssertFalse(g.addKeeUrl("x.example", defaultMatchAccuracy: .domain))
        XCTAssertEqual(v1(g), "")
        XCTAssertNil(v2(g))
    }

    // MARK: no configuration

    func testNoConfigEmptyRawURLSetsRawURL() {
        let e = entry()
        XCTAssertTrue(e.addKeeUrl("https://x.example", defaultMatchAccuracy: .domain))
        XCTAssertEqual(e.rawURL, "https://x.example")
        XCTAssertNil(v2(e))
        XCTAssertNil(v1(e))
    }

    func testNoConfigAndRawURLAlreadyEqualChangesNothing() {
        let e = entry(rawURL: "https://x.example")
        XCTAssertFalse(e.addKeeUrl("https://x.example", defaultMatchAccuracy: .domain))
        XCTAssertEqual(e.rawURL, "https://x.example")
        XCTAssertNil(v2(e))
        XCTAssertNil(v1(e))
    }

    func testNoConfigNamesTheDatabaseDefaultMethod() {
        for method in [KPRPCMatchAccuracy.hostname, .exact] {
            let e = entry(rawURL: "https://main.example")
            XCTAssertTrue(e.addKeeUrl("https://x.example", defaultMatchAccuracy: method))
            let matchers = parse(v2(e))["matcherConfigs"] as? [NSDictionary]
            XCTAssertEqual(matchers, [["matcherType": "Url", "urlMatchMethod": method.rawValue]])
        }
        let domain = entry(rawURL: "https://main.example")
        XCTAssertTrue(domain.addKeeUrl("https://x.example", defaultMatchAccuracy: .domain))
        XCTAssertEqual(parse(v2(domain))["matcherConfigs"] as? [NSDictionary], [["matcherType": "Url"]])
        // An existing configuration keeps its own method.
        let existing = entry(v2: #"{"matcherConfigs":[{"matcherType":"Url"}]}"#, rawURL: "https://main.example")
        XCTAssertTrue(existing.addKeeUrl("https://x.example", defaultMatchAccuracy: .exact))
        XCTAssertEqual(parse(v2(existing))["matcherConfigs"] as? [NSDictionary], [["matcherType": "Url"]])
    }

    func testNoConfigCreatesDefaultV2() {
        let url = #"https://[2001:db8::1]/a"b\c"#
        let e = entry(rawURL: "https://main.example")
        XCTAssertTrue(e.addKeeUrl(url, defaultMatchAccuracy: .domain))
        XCTAssertNil(v1(e))
        XCTAssertEqual(e.rawURL, "https://main.example")
        let map = parse(v2(e))
        XCTAssertEqual(map["version"] as? Int, 2)
        XCTAssertEqual(map["authenticationMethods"] as? [String], ["password"])
        XCTAssertEqual(map["altUrls"] as? [String], [url])
        let matchers = map["matcherConfigs"] as? [NSDictionary]
        XCTAssertEqual(matchers, [["matcherType": "Url"]])
        XCTAssertNil(matchers?.first?["urlMatchMethod"])
        let fields = map["fields"] as? [NSDictionary] ?? []
        XCTAssertEqual(fields.map { $0["valuePath"] as? String }, ["UserName", "Password"])
        XCTAssertEqual(fields.map { $0["type"] as? String }, ["Text", "Password"])
        XCTAssertEqual(fields.map { ($0["matcherConfigs"] as? [NSDictionary])?.first?["matcherType"] as? String },
                       ["UsernameDefaultHeuristic", "PasswordDefaultHeuristic"])
        XCTAssertEqual(Set(fields.compactMap { $0["uuid"] as? String }).count, 2)
        let config = KPRPCEntryConfig.forEntry(e)
        XCTAssertEqual(config.altUrls, [url])
        XCTAssertEqual(config.urlMatchMethod, .domain)
        XCTAssertFalse(v2(e)!.contains("\\/"))
    }

    // MARK: pure helper

    func testAddUrlHelperOutcomes() {
        XCTAssertEqual(KPRPCEntryConfigEditor.addUrl("a", toList: "altUrls", in: "{", rawURL: ""), .failed)
        XCTAssertEqual(KPRPCEntryConfigEditor.addUrl("a", toList: "altUrls", in: #"{"altUrls":["a"]}"#, rawURL: ""),
                       .alreadyPresent)
        XCTAssertEqual(KPRPCEntryConfigEditor.addUrl("a", toList: "altUrls", in: "{}", rawURL: "a"), .alreadyPresent)
        XCTAssertEqual(KPRPCEntryConfigEditor.addUrl("a", toList: "altUrls", in: "{}", rawURL: ""),
                       .added(#"{"altUrls":["a"]}"#))
    }
}
