import XCTest
@testable import KdbxSwift

final class KPRPCDatabaseSettingsTests: XCTestCase {
    private func parse(_ json: String) -> KPRPCDatabaseSettings { KPRPCDatabaseSettings.parse(json) }

    func testFull() {
        let settings = parse(#"{"version":3,"defaultMatchAccuracy":"Hostname","matchedURLAccuracyOverrides":{"Bank.com":"Exact","b.co.uk":"Domain","c.org":"Hostname"},"x":1}"#)
        XCTAssertEqual(settings.defaultMatchAccuracy, .hostname)
        XCTAssertEqual(settings.matchAccuracyOverrides, ["bank.com": .exact, "b.co.uk": .domain, "c.org": .hostname])
    }

    func testDefaultsForMissingUnknownAndWrongType() {
        XCTAssertEqual(parse("{}"), .defaults)
        XCTAssertEqual(parse(#"{"defaultMatchAccuracy":"Nope"}"#).defaultMatchAccuracy, .domain)
        XCTAssertEqual(parse(#"{"defaultMatchAccuracy":3}"#).defaultMatchAccuracy, .domain)
        XCTAssertEqual(parse(#"{"defaultMatchAccuracy":null}"#).defaultMatchAccuracy, .domain)
        XCTAssertEqual(parse(#"{"defaultMatchAccuracy":"exact"}"#).defaultMatchAccuracy, .domain)
        XCTAssertEqual(parse(#"{"defaultMatchAccuracy":"Exact"}"#).defaultMatchAccuracy, .exact)
    }

    func testOverridesMissingOrNullAreEmpty() {
        XCTAssertEqual(parse(#"{"defaultMatchAccuracy":"Exact"}"#).matchAccuracyOverrides, [:])
        let nulled = parse(#"{"defaultMatchAccuracy":"Exact","matchedURLAccuracyOverrides":null}"#)
        XCTAssertEqual(nulled, KPRPCDatabaseSettings(defaultMatchAccuracy: .exact, matchAccuracyOverrides: [:]))
    }

    func testOverridesNotAnObjectMakesWholeConfigUnreadable() {
        for bad in ["[]", "\"x\"", "5", "true", #"["a.com"]"#] {
            let json = #"{"defaultMatchAccuracy":"Exact","matchedURLAccuracyOverrides":\#(bad)}"#
            XCTAssertEqual(parse(json), .defaults, bad)
        }
    }

    func testBadSingleOverridesAreIgnored() {
        let settings = parse(#"{"matchedURLAccuracyOverrides":{"a.com":"Exact","b.com":"Nope","c.com":4,"d.com":null,"e.com":["Exact"]}}"#)
        XCTAssertEqual(settings.matchAccuracyOverrides, ["a.com": .exact])
    }

    func testInvalidJsonGivesDefaults() {
        for bad in ["", "{", "[]", "null", "\"Exact\"", "5", #"{"defaultMatchAccuracy":"Exact""#] {
            XCTAssertEqual(parse(bad), .defaults, bad)
        }
    }

    func testReadsFromRealDatabase() {
        let db = Database2.makeNewV4()
        XCTAssertEqual(KPRPCDatabaseSettings.forDatabase(db), .defaults)
        let json = #"{"defaultMatchAccuracy":"Hostname","matchedURLAccuracyOverrides":{"bank.com":"Exact"}}"#
        db.meta.customData[KPRPCDatabaseSettings.customDataKey] = CustomData2.Item(value: json, lastModificationTime: nil)
        XCTAssertEqual(db.metaCustomDataValue(forKey: "KeePassRPC.Config"), json)
        let settings = KPRPCDatabaseSettings.forDatabase(db)
        XCTAssertEqual(settings.defaultMatchAccuracy, .hostname)
        XCTAssertEqual(settings.matchAccuracyOverrides, ["bank.com": .exact])
        XCTAssertNil(db.metaCustomDataValue(forKey: "missing"))
    }
}
