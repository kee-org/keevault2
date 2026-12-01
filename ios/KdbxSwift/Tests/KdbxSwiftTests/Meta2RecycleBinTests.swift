import XCTest
@testable import KdbxSwift

final class Meta2RecycleBinTests: XCTestCase {
    private static let changedTime = Date(timeIntervalSince1970: 1_700_000_000)

    // input, value read, written text (nil = empty element)
    private let cases: [(input: String?, read: Bool?, written: String?)] = [
        (nil, nil, nil),
        ("", nil, nil),
        ("null", nil, nil),
        ("NULL", nil, nil),
        ("True", true, "True"),
        ("true", true, "True"),
        ("TRUE", true, "True"),
        ("yes", true, "True"),
        ("Yes", true, "True"),
        ("1", true, "True"),
        ("enabled", true, "True"),
        ("Enabled", true, "True"),
        ("checked", true, "True"),
        ("CHECKED", true, "True"),
        ("False", false, "False"),
        ("false", false, "False"),
        ("FALSE", false, "False"),
        ("0", false, "False"),
        ("no", false, "False"),
        ("maybe", false, "False"),
    ]

    private func metaXml(recycleBinEnabled input: String?) -> AEXMLElement {
        let db = Database2.makeNewV4()
        let xml = AEXMLElement(name: Xml2.meta)
        xml.addChild(name: Xml2.recycleBinEnabled, value: input)
        xml.addChild(name: Xml2.recycleBinChanged, value: db.dateToXMLString(Self.changedTime))
        return xml
    }

    private func load(_ xml: AEXMLElement, into db: Database2) throws {
        try db.meta.load(
            xml: xml,
            formatVersion: .v4,
            streamCipher: db.header.streamCipher,
            timeParser: db
        )
    }

    private func write(_ db: Database2) throws -> AEXMLElement {
        try db.meta.toXml(
            streamCipher: db.header.streamCipher,
            formatVersion: .v4,
            timeFormatter: db
        )
    }

    func testReadWriteAndReload() throws {
        for (input, read, written) in cases {
            let label = input.map { "'\($0)'" } ?? "empty element"
            let db = Database2.makeNewV4()
            try load(metaXml(recycleBinEnabled: input), into: db)
            XCTAssertEqual(db.meta.recycleBinEnabled, read, label)
            XCTAssertEqual(db.meta.isRecycleBinEnabled, read != false, label)

            let out = try write(db)
            let elements = out.children.filter { $0.name == Xml2.recycleBinEnabled }
            XCTAssertEqual(elements.count, 1, label)
            if let written {
                XCTAssertEqual(elements.first?.value, written, label)
            } else {
                XCTAssertTrue((elements.first?.value ?? "").isEmpty, label)
            }

            // Reload both the element and its serialised text
            let reloaded = Database2.makeNewV4()
            try load(out, into: reloaded)
            XCTAssertEqual(reloaded.meta.recycleBinEnabled, read, label)

            let parsed = try AEXMLDocument(xml: out.xml)
            let reparsed = Database2.makeNewV4()
            try load(parsed.root, into: reparsed)
            XCTAssertEqual(reparsed.meta.recycleBinEnabled, read, label)
            XCTAssertEqual(reparsed.meta.isRecycleBinEnabled, read != false, label)

            XCTAssertEqual(
                db.meta.recycleBinChangedTime.timeIntervalSince1970,
                Self.changedTime.timeIntervalSince1970, label)
            XCTAssertEqual(
                reloaded.meta.recycleBinChangedTime.timeIntervalSince1970,
                Self.changedTime.timeIntervalSince1970, label)
            XCTAssertEqual(
                reparsed.meta.recycleBinChangedTime.timeIntervalSince1970,
                Self.changedTime.timeIntervalSince1970, label)
        }
    }

    func testMissingElementKeepsDefaultEnabled() throws {
        let db = Database2.makeNewV4()
        let xml = AEXMLElement(name: Xml2.meta)
        try load(xml, into: db)
        XCTAssertEqual(db.meta.recycleBinEnabled, true)
        XCTAssertTrue(db.meta.isRecycleBinEnabled)
        let out = try write(db)
        XCTAssertEqual(out.children.filter { $0.name == Xml2.recycleBinEnabled }.first?.value, Xml2._true)
    }
}
