import XCTest
@testable import KdbxSwift

final class KPRPCEntryConfigTests: XCTestCase {
    private func v2(_ json: String) -> KPRPCEntryConfig? { KPRPCEntryConfig.parseV2(json) }
    private func v1(_ json: String) -> KPRPCEntryConfig? { KPRPCEntryConfig.parseV1(json) }

    private func entry(v2 v2Json: String? = nil, v1 v1Json: String? = nil) -> Entry2 {
        let entry = Entry2(database: nil)
        if let v2Json = v2Json {
            entry.customData[KPRPCEntryConfig.customDataKey] = CustomData2.Item(value: v2Json, lastModificationTime: nil)
        }
        if let v1Json = v1Json {
            entry.setField(name: KPRPCEntryConfig.customDataKey, value: v1Json, isProtected: true)
        }
        return entry
    }

    // MARK: v2

    func testV2Hide() {
        XCTAssertEqual(v2(#"{"matcherConfigs":[{"matcherType":"Hide"}]}"#)?.hide, true)
        XCTAssertEqual(v2(#"{"matcherConfigs":[{"matcherType":"Hide","extra":1,"n":{"a":[1]}}]}"#)?.hide, true)
        XCTAssertEqual(v2(#"{"matcherConfigs":[{"matcherType":"Url"},{"matcherType":"Hide"}]}"#)?.hide, true)
        XCTAssertEqual(v2(#"{"matcherConfigs":[{"matcherType":"Url"}]}"#)?.hide, false)
    }

    func testV2NoAltUrlsAndNullLists() {
        let config = v2(#"{"matcherConfigs":[{"matcherType":"Url"}]}"#)
        XCTAssertEqual(config?.altUrls, [])
        XCTAssertEqual(config?.blockedUrls, [])
        let nulls = v2(#"{"altUrls":null,"blockedUrls":null,"matcherConfigs":null}"#)
        XCTAssertEqual(nulls, KPRPCEntryConfig(hide: false, altUrls: [], blockedUrls: [], urlMatchMethod: .domain))
        XCTAssertEqual(v2("{}")?.urlMatchMethod, .domain)
    }

    func testV2Lists() {
        let config = v2(#"{"altUrls":["https://a.example/x","b.example"],"blockedUrls":["c.example"]}"#)
        XCTAssertEqual(config?.altUrls, ["https://a.example/x", "b.example"])
        XCTAssertEqual(config?.blockedUrls, ["c.example"])
    }

    func testV2Method() {
        func method(_ matchers: String) -> KPRPCMatchAccuracy? {
            v2(#"{"matcherConfigs":\#(matchers)}"#)?.urlMatchMethod
        }
        XCTAssertEqual(method(#"[{"matcherType":"Url","urlMatchMethod":"Exact"}]"#), .exact)
        XCTAssertEqual(method(#"[{"matcherType":"Url","urlMatchMethod":"Hostname"}]"#), .hostname)
        XCTAssertEqual(method(#"[{"matcherType":"Url","urlMatchMethod":"Domain"}]"#), .domain)
        XCTAssertEqual(method(#"[{"matcherType":"Url"}]"#), .domain)
        XCTAssertEqual(method(#"[{"matcherType":"Url","urlMatchMethod":null}]"#), .domain)
        XCTAssertEqual(method(#"[{"matcherType":"Url","urlMatchMethod":"Regex"}]"#), .domain)
        XCTAssertEqual(method(#"[{"matcherType":"Url","urlMatchMethod":2}]"#), .domain)
        XCTAssertEqual(method("[]"), .domain)
        // Only the first Url matcher counts.
        XCTAssertEqual(method(#"[{"matcherType":"Url","urlMatchMethod":"Exact"},{"matcherType":"Url","urlMatchMethod":"Hostname"}]"#), .exact)
        XCTAssertEqual(method(#"[{"matcherType":"Url"},{"matcherType":"Url","urlMatchMethod":"Hostname"}]"#), .domain)
        // Null matchers are skipped.
        XCTAssertEqual(method(#"[null,{"matcherType":"Url","urlMatchMethod":"Hostname"}]"#), .hostname)
    }

    func testV2Unreadable() {
        let bad = [
            "", "not json", "[]", "\"x\"", "5", "null", "{",
            #"{"altUrls":"a"}"#, #"{"altUrls":{}}"#, #"{"altUrls":[1]}"#, #"{"altUrls":["a",null]}"#,
            #"{"blockedUrls":true}"#, #"{"blockedUrls":["a",2]}"#,
            #"{"matcherConfigs":{}}"#, #"{"matcherConfigs":"Hide"}"#, #"{"matcherConfigs":["Hide"]}"#,
            #"{"matcherConfigs":[[]]}"#, #"{"matcherConfigs":[{"matcherType":"Hide"},5]}"#,
        ]
        for json in bad {
            XCTAssertNil(v2(json), json)
        }
    }

    // MARK: v1

    func testV1Hide() {
        XCTAssertEqual(v1(#"{"hide":true}"#)?.hide, true)
        XCTAssertEqual(v1(#"{"hide": true}"#)?.hide, true)
        XCTAssertEqual(v1(#"{"hide" : true , "altURLs":[]}"#)?.hide, true)
        XCTAssertEqual(v1(#"{"hide":false}"#)?.hide, false)
        XCTAssertEqual(v1("{}")?.hide, false)
    }

    func testV1NonBooleansAreFalse() {
        for value in ["1", "0", "2", "1.0", #""true""#, "null", "[true]", "{}"] {
            let config = v1(#"{"hide":\#(value),"blockHostnameOnlyMatch":\#(value),"blockDomainOnlyMatch":\#(value)}"#)
            XCTAssertEqual(config, KPRPCEntryConfig(hide: false, altUrls: [], blockedUrls: [], urlMatchMethod: .domain), value)
        }
    }

    func testV1Method() {
        XCTAssertEqual(v1(#"{"blockHostnameOnlyMatch":true}"#)?.urlMatchMethod, .exact)
        XCTAssertEqual(v1(#"{"blockDomainOnlyMatch":true}"#)?.urlMatchMethod, .hostname)
        XCTAssertEqual(v1(#"{"blockHostnameOnlyMatch":true,"blockDomainOnlyMatch":true}"#)?.urlMatchMethod, .exact)
        XCTAssertEqual(v1(#"{"blockHostnameOnlyMatch":false,"blockDomainOnlyMatch":true}"#)?.urlMatchMethod, .hostname)
        XCTAssertEqual(v1(#"{"blockHostnameOnlyMatch":false,"blockDomainOnlyMatch":false}"#)?.urlMatchMethod, .domain)
        XCTAssertEqual(v1("{}")?.urlMatchMethod, .domain)
    }

    func testV1Lists() {
        let config = v1(#"{"altURLs":["a.example"],"blockedURLs":["b.example"],"altUrls":["ignored"]}"#)
        XCTAssertEqual(config?.altUrls, ["a.example"])
        XCTAssertEqual(config?.blockedUrls, ["b.example"])
        XCTAssertEqual(v1(#"{"altURLs":null}"#)?.altUrls, [])
    }

    func testV1Unreadable() {
        for json in ["", "nope", "[]", "true", #"{"altURLs":"a"}"#, #"{"altURLs":[1]}"#, #"{"blockedURLs":5}"#] {
            XCTAssertNil(v1(json), json)
        }
    }

    // MARK: entries

    func testEntryWithNothingIsUnconfigured() {
        let config = KPRPCEntryConfig.forEntry(entry())
        XCTAssertEqual(config, .unconfigured)
        XCTAssertNil(config.urlMatchMethod)
        XCTAssertFalse(config.hide)
    }

    func testEntryV2IsPreferredOverV1() {
        let config = KPRPCEntryConfig.forEntry(entry(v2: #"{"altUrls":["v2.example"]}"#, v1: #"{"hide":true,"altURLs":["v1.example"]}"#))
        XCTAssertEqual(config.altUrls, ["v2.example"])
        XCTAssertFalse(config.hide)
        XCTAssertEqual(config.urlMatchMethod, .domain)
    }

    func testEntryV1Only() {
        let config = KPRPCEntryConfig.forEntry(entry(v1: #"{"hide":true,"blockHostnameOnlyMatch":true}"#))
        XCTAssertTrue(config.hide)
        XCTAssertEqual(config.urlMatchMethod, .exact)
    }

    func testEntryCorruptV2FallsBackToV1() {
        for bad in ["", "garbage", #"{"altUrls":5}"#] {
            let config = KPRPCEntryConfig.forEntry(entry(v2: bad, v1: #"{"hide":true,"altURLs":["v1.example"]}"#))
            XCTAssertTrue(config.hide, bad)
            XCTAssertEqual(config.altUrls, ["v1.example"], bad)
        }
    }

    func testEntryBothCorruptIsUnconfigured() {
        let config = KPRPCEntryConfig.forEntry(entry(v2: "garbage", v1: "{"))
        XCTAssertEqual(config, .unconfigured)
        XCTAssertNil(config.urlMatchMethod)
    }

    func testEntryCorruptV2WithoutV1IsUnconfigured() {
        XCTAssertEqual(KPRPCEntryConfig.forEntry(entry(v2: #"{"matcherConfigs":5}"#)), .unconfigured)
    }

    func testReadingDoesNotChangeStoredStrings() {
        let v2Json = #"{"matcherConfigs":[{"matcherType":"Hide","x":1}],"altUrls":["a"],"unknown":{"k":[1,2]}}"#
        let v1Json = #"{"hide": true,"altURLs":["b"]}"#
        let corrupt = "{broken"
        let cases: [(String?, String?)] = [(v2Json, v1Json), (corrupt, v1Json), (corrupt, corrupt), (nil, v1Json), (v2Json, nil)]
        for (v2Value, v1Value) in cases {
            let e = entry(v2: v2Value, v1: v1Value)
            _ = KPRPCEntryConfig.forEntry(e)
            XCTAssertEqual(e.customData[KPRPCEntryConfig.customDataKey]?.value, v2Value)
            XCTAssertEqual(e.getField(KPRPCEntryConfig.customDataKey)?.value, v1Value)
            XCTAssertEqual(e.customData[KPRPCEntryConfig.customDataKey]?.lastModificationTime, nil)
        }
    }
}
