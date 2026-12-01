import Foundation
import Logging

final class Meta2: Eraseable {
    public static let generatorName = "Kee Vault 2" 
    public static let defaultMaintenanceHistoryDays: UInt32 = 365
    public static let defaultHistoryMaxItems: Int32 = 10 
    public static let defaultHistoryMaxSize: Int64 = 6*1024*1024 
    
    struct MemoryProtection {
        private(set) var isProtectTitle: Bool = false
        private(set) var isProtectUserName: Bool = false
        private(set) var isProtectPassword: Bool = false
        private(set) var isProtectURL: Bool = false
        private(set) var isProtectNotes: Bool = false

        mutating func erase() {
            isProtectTitle = false
            isProtectUserName = false
            isProtectPassword = true
            isProtectURL = false
            isProtectNotes = false
        }
        
        mutating func load(xml: AEXMLElement) throws {
            assert(xml.name == Xml2.memoryProtection)
            Logger.mainLog.trace("Loading XML: memory protection")
            
            erase()
            for tag in xml.children {
                switch tag.name {
                case Xml2.protectTitle:
                    isProtectTitle = Bool(string: tag.value)
                case Xml2.protectUserName:
                    isProtectUserName = Bool(string: tag.value)
                case Xml2.protectPassword:
                    isProtectPassword = Bool(string: tag.value)
                case Xml2.protectURL:
                    isProtectURL = Bool(string: tag.value)
                case Xml2.protectNotes:
                    isProtectNotes = Bool(string: tag.value)
                default:
                    Logger.mainLog.error("Unexpected XML tag in Meta/MemoryProtection", metadata: ["name": "\(tag.name)"])
                    throw Xml2.ParsingError.unexpectedTag(
                        actual: tag.name,
                        expected: "Meta/MemoryProtection/*")
                }
            }
        }
        
        func toXml() -> AEXMLElement {
            Logger.mainLog.trace("Generating XML: memory protection")
            let xmlMP = AEXMLElement(name: Xml2.memoryProtection)
            xmlMP.addChild(
                name: Xml2.protectTitle,
                value: isProtectTitle ? Xml2._true : Xml2._false)
            xmlMP.addChild(
                name: Xml2.protectUserName,
                value: isProtectUserName ? Xml2._true : Xml2._false)
            xmlMP.addChild(
                name: Xml2.protectPassword,
                value: isProtectPassword ? Xml2._true : Xml2._false)
            xmlMP.addChild(
                name: Xml2.protectURL,
                value: isProtectURL ? Xml2._true : Xml2._false)
            xmlMP.addChild(
                name: Xml2.protectNotes,
                value: isProtectNotes ? Xml2._true : Xml2._false)
            return xmlMP
        }
    }
    
    private unowned let database: Database2
    private(set) var generator: String
    internal var headerHash: ByteArray? 
    private(set) var settingsChangedTime: Date
    private(set) var databaseName: String
    private(set) var databaseNameChangedTime: Date
    private(set) var databaseDescription: String
    private(set) var databaseDescriptionChangedTime: Date
    private(set) var defaultUserName: String
    private(set) var defaultUserNameChangedTime: Date
    private(set) var maintenanceHistoryDays: UInt32
    private(set) var colorString: String
    internal var masterKeyChangedTime: Date 
    private(set) var masterKeyChangeRec: Int64 
    private(set) var masterKeyChangeForce: Int64 
    internal var masterKeyChangeForceOnce: Bool 
    private(set) var memoryProtection: MemoryProtection
    /// Nil (an empty or "null" element) means enabled, as in kdbx.dart.
    private(set) var recycleBinEnabled: Bool?
    var isRecycleBinEnabled: Bool { recycleBinEnabled != false }
    private(set) var recycleBinGroupUUID: UUID
    internal var recycleBinChangedTime: Date
    private(set) var entryTemplatesGroupUUID: UUID
    private(set) var entryTemplatesGroupChangedTime: Date
    private(set) var historyMaxItems: Int32
    private(set) var historyMaxSize: Int64
    private(set) var lastSelectedGroupUUID: UUID
    private(set) var lastTopVisibleGroupUUID: UUID
    private(set) var customData: CustomData2
    private(set) var customIcons: [CustomIcon2]
    
    init(database: Database2) {
        self.database = database
        generator = ""
        headerHash = nil
        settingsChangedTime = Date.now
        databaseName = ""
        databaseNameChangedTime = Date.now
        databaseDescription = ""
        databaseDescriptionChangedTime = Date.now
        defaultUserName = ""
        defaultUserNameChangedTime = Date.now
        maintenanceHistoryDays = Meta2.defaultMaintenanceHistoryDays
        colorString = ""
        masterKeyChangedTime = Date.now
        masterKeyChangeRec = Int64(-1)
        masterKeyChangeForce = Int64(-1)
        masterKeyChangeForceOnce = false
        memoryProtection = MemoryProtection()
        recycleBinEnabled = true
        recycleBinGroupUUID = UUID.ZERO
        recycleBinChangedTime = Date.now
        entryTemplatesGroupUUID = UUID.ZERO
        entryTemplatesGroupChangedTime = Date.now
        historyMaxItems = Meta2.defaultHistoryMaxItems
        historyMaxSize = Meta2.defaultHistoryMaxSize
        lastSelectedGroupUUID = UUID.ZERO
        lastTopVisibleGroupUUID = UUID.ZERO
        customData = CustomData2(database: database)
        customIcons = []
    }
    deinit {
        erase()
    }
    
    func erase() {
        generator.erase()
        headerHash?.erase()
        settingsChangedTime = Date.now
        databaseName.erase()
        databaseNameChangedTime = Date.now
        databaseDescription.erase()
        databaseDescriptionChangedTime = Date.now
        defaultUserName.erase()
        defaultUserNameChangedTime = Date.now
        maintenanceHistoryDays = Meta2.defaultMaintenanceHistoryDays
        colorString.erase()
        masterKeyChangedTime = Date.now
        masterKeyChangeRec = Int64(-1)
        masterKeyChangeForce = Int64(-1)
        masterKeyChangeForceOnce = false
        memoryProtection.erase()
        recycleBinEnabled = true
        recycleBinGroupUUID.erase()
        recycleBinChangedTime = Date.now
        entryTemplatesGroupUUID.erase()
        entryTemplatesGroupChangedTime = Date.now
        historyMaxItems = Meta2.defaultHistoryMaxItems
        historyMaxSize = Meta2.defaultHistoryMaxSize
        lastSelectedGroupUUID.erase()
        lastTopVisibleGroupUUID.erase()
        customData.erase()
        customIcons.erase()
    }
    
    func loadDefaultValuesV4() {
        erase()
        generator = Meta2.generatorName
    }
    
    func load(
        xml: AEXMLElement,
        formatVersion: Database2.FormatVersion,
        streamCipher: StreamCipher,
        timeParser: Database2XMLTimeParser
    ) throws {
        assert(xml.name == Xml2.meta)
        Logger.mainLog.trace("Loading XML: meta")
        erase()
        
        for tag in xml.children {
            switch tag.name {
            case Xml2.generator:
                self.generator = tag.value ?? ""
                Logger.mainLog.info("Database was last edited by", metadata: ["public:generator": "\(self.generator)"])
            case Xml2.settingsChanged: 
                guard formatVersion >= .v4 else {
                    Logger.mainLog.error("Found tag in non-V4 database", metadata: ["public:name": "\(tag.name)"])
                    throw Xml2.ParsingError.unexpectedTag(actual: tag.name, expected: nil)
                }
                self.settingsChangedTime = timeParser.xmlStringToDate(tag.value) ?? Date.now
            case Xml2.headerHash:
                    Logger.mainLog.warning("Found tag in non-V3 database. Ignoring", metadata: ["public:name": "\(tag.name)"])
                    continue
            case Xml2.databaseName:
                self.databaseName = tag.value ?? ""
            case Xml2.databaseNameChanged:
                self.databaseNameChangedTime = timeParser.xmlStringToDate(tag.value) ?? Date.now
            case Xml2.databaseDescription:
                self.databaseDescription = tag.value ?? ""
            case Xml2.databaseDescriptionChanged:
                self.databaseDescriptionChangedTime =
                    timeParser.xmlStringToDate(tag.value) ?? Date.now
            case Xml2.defaultUserName:
                self.defaultUserName = tag.value ?? ""
            case Xml2.defaultUserNameChanged:
                self.defaultUserNameChangedTime = timeParser.xmlStringToDate(tag.value) ?? Date.now
            case Xml2.maintenanceHistoryDays:
                self.maintenanceHistoryDays =
                    UInt32(tag.value) ?? Meta2.defaultMaintenanceHistoryDays
            case Xml2.color:
                self.colorString = tag.value ?? ""
            case Xml2.masterKeyChanged:
                self.masterKeyChangedTime = timeParser.xmlStringToDate(tag.value) ?? Date.now
            case Xml2.masterKeyChangeRec:
                self.masterKeyChangeRec = Int64(tag.value) ?? -1
            case Xml2.masterKeyChangeForce:
                self.masterKeyChangeForce = Int64(tag.value) ?? -1
            case Xml2.masterKeyChangeForceOnce:
                self.masterKeyChangeForceOnce = Bool(string: tag.value)
            case Xml2.memoryProtection:
                try memoryProtection.load(xml: tag)
                Logger.mainLog.trace("Memory protection loaded OK")
            case Xml2.customIcons:
                try loadCustomIcons(xml: tag, timeParser: timeParser)
                Logger.mainLog.trace("Custom icons loaded OK", metadata: ["public:count": "\(self.customIcons.count)"])
            case Xml2.recycleBinEnabled:
                self.recycleBinEnabled = Meta2.parseNullableBool(tag.value)
            case Xml2.recycleBinUUID:
                self.recycleBinGroupUUID = UUID(base64Encoded: tag.value) ?? UUID.ZERO
            case Xml2.recycleBinChanged:
                self.recycleBinChangedTime = timeParser.xmlStringToDate(tag.value) ?? Date.now
            case Xml2.entryTemplatesGroup:
                self.entryTemplatesGroupUUID = UUID(base64Encoded: tag.value) ?? UUID.ZERO
            case Xml2.entryTemplatesGroupChanged:
                self.entryTemplatesGroupChangedTime =
                    timeParser.xmlStringToDate(tag.value) ?? Date.now
            case Xml2.historyMaxItems:
                self.historyMaxItems = Int32(tag.value) ?? -1
            case Xml2.historyMaxSize:
                self.historyMaxSize = Int64(tag.value) ?? -1
            case Xml2.lastSelectedGroup:
                self.lastSelectedGroupUUID = UUID(base64Encoded: tag.value) ?? UUID.ZERO
            case Xml2.lastTopVisibleGroup:
                self.lastTopVisibleGroupUUID = UUID(base64Encoded: tag.value) ?? UUID.ZERO
            case Xml2.binaries:
                try loadBinaries(xml: tag, formatVersion: formatVersion, streamCipher: streamCipher)
                Logger.mainLog.trace("Binaries loaded OK", metadata: ["public:count": "\(self.database.binaries.count)"])
            case Xml2.customData:
                try customData.load(
                    xml: tag,
                    streamCipher: streamCipher,
                    timeParser: timeParser,
                    xmlParentName: "Meta"
                ) 
                Logger.mainLog.trace("Custom data loaded OK", metadata: ["public:count": "\(self.customData.count)"])
            default:
                Logger.mainLog.error("Unexpected XML tag in Meta", metadata: ["name": "\(tag.name)"])
                throw Xml2.ParsingError.unexpectedTag(actual: tag.name, expected: "Meta/*")
            }
        }
    }
    
    /// Reads a flag as kdbx.dart's NullableBooleanNode does, except that values it rejects read as false.
    static func parseNullableBool(_ string: String?) -> Bool? {
        switch (string ?? "").lowercased() {
        case "", "null":
            return nil
        case "true", "yes", "1", "enabled", "checked":
            return true
        default:
            return false
        }
    }
    
    func loadCustomIcons(xml: AEXMLElement, timeParser: Database2XMLTimeParser) throws {
        assert(xml.name == Xml2.customIcons)
        Logger.mainLog.trace("Loading XML: custom icons")
        for tag in xml.children {
            switch tag.name {
            case Xml2.icon:
                let icon = CustomIcon2()
                try icon.load(xml: tag, timeParser: timeParser) 
                customIcons.append(icon)
                Logger.mainLog.trace("Custom icon loaded OK")
            default:
                Logger.mainLog.error("Unexpected XML tag in Meta/CustomIcons", metadata: ["name": "\(tag.name)"])
                throw Xml2.ParsingError.unexpectedTag(
                    actual: tag.name,
                    expected: "Meta/CustomIcons/*")
            }
        }
    }
    
    func loadBinaries(
        xml: AEXMLElement,
        formatVersion: Database2.FormatVersion,
        streamCipher: StreamCipher
    ) throws {
        assert(xml.name == Xml2.binaries)
            if let tag = xml.children.first {
                Logger.mainLog.error("Unexpected XML content in V4 Meta/Binaries", metadata: ["name": "\(tag.name)"])
                throw Xml2.ParsingError.unexpectedTag(actual: tag.name, expected: nil)
            } else {
                Logger.mainLog.warning("Found empty Meta/Binaries in a V4 database, ignoring.")
            }
            return
    }

    func createRecycleBinGroup() -> Group2 {
        assert(recycleBinGroupUUID == UUID.ZERO)
        
        let backupGroup = Group2(database: database)
        backupGroup.uuid = UUID()
        backupGroup.name = NSLocalizedString(
            "[Database2/backupGroupName] Recycle Bin",
            bundle: Bundle.framework,
            value: "Recycle Bin",
            comment: "Name of a group which contains deleted entries")
        backupGroup.iconID = IconID.trashBin
        backupGroup.isDeleted = true
        backupGroup.isAutoTypeEnabled = false
        backupGroup.isSearchingEnabled = false

        self.recycleBinGroupUUID = backupGroup.uuid
        self.recycleBinChangedTime = Date.now
        
        return backupGroup
    }
    
    func resetRecycleBinGroupUUID() {
        recycleBinGroupUUID = UUID.ZERO
        self.recycleBinChangedTime = Date.now
    }
    
    func toXml(
        streamCipher: StreamCipher,
        formatVersion: Database2.FormatVersion,
        timeFormatter: Database2XMLTimeFormatter
    ) throws -> AEXMLElement {
        Logger.mainLog.trace("Generating XML: meta")
        let xmlMeta = AEXMLElement(name: Xml2.meta)
        xmlMeta.addChild(name: Xml2.generator, value: Meta2.generatorName)
        
            xmlMeta.addChild(
                name: Xml2.settingsChanged,
                value: settingsChangedTime.base64EncodedString())
        xmlMeta.addChild(
            name: Xml2.databaseName,
            value: databaseName)
        xmlMeta.addChild(
            name: Xml2.databaseNameChanged,
            value: timeFormatter.dateToXMLString(databaseNameChangedTime))
        xmlMeta.addChild(
            name: Xml2.databaseDescription,
            value: databaseDescription)
        xmlMeta.addChild(
            name: Xml2.databaseDescriptionChanged,
            value: timeFormatter.dateToXMLString(databaseDescriptionChangedTime))
        xmlMeta.addChild(
            name: Xml2.defaultUserName,
            value: defaultUserName)
        xmlMeta.addChild(
            name: Xml2.defaultUserNameChanged,
            value: timeFormatter.dateToXMLString(defaultUserNameChangedTime))
        xmlMeta.addChild(
            name: Xml2.maintenanceHistoryDays,
            value: String(maintenanceHistoryDays))
        xmlMeta.addChild(
            name: Xml2.color,
            value: colorString)
        xmlMeta.addChild(
            name: Xml2.masterKeyChanged,
            value: timeFormatter.dateToXMLString(masterKeyChangedTime))
        xmlMeta.addChild(
            name: Xml2.masterKeyChangeRec,
            value: String(masterKeyChangeRec))
        xmlMeta.addChild(
            name: Xml2.masterKeyChangeForce,
            value: String(masterKeyChangeForce))
        if masterKeyChangeForceOnce {
            xmlMeta.addChild(
                name: Xml2.masterKeyChangeForceOnce,
                value: masterKeyChangeForceOnce ? Xml2._true : Xml2._false)
        }
        xmlMeta.addChild(memoryProtection.toXml())
        xmlMeta.addChild(
            name: Xml2.recycleBinEnabled,
            value: recycleBinEnabled.map { $0 ? Xml2._true : Xml2._false })
        xmlMeta.addChild(
            name: Xml2.recycleBinUUID,
            value: recycleBinGroupUUID.base64EncodedString())
        xmlMeta.addChild(
            name: Xml2.recycleBinChanged,
            value: timeFormatter.dateToXMLString(recycleBinChangedTime))
        xmlMeta.addChild(
            name: Xml2.entryTemplatesGroup,
            value: entryTemplatesGroupUUID.base64EncodedString())
        xmlMeta.addChild(
            name: Xml2.entryTemplatesGroupChanged,
            value: timeFormatter.dateToXMLString(entryTemplatesGroupChangedTime))
        xmlMeta.addChild(
            name: Xml2.historyMaxItems,
            value: String(historyMaxItems))
        xmlMeta.addChild(
            name: Xml2.historyMaxSize,
            value: String(historyMaxSize))
        xmlMeta.addChild(
            name: Xml2.lastSelectedGroup,
            value: lastSelectedGroupUUID.base64EncodedString())
        xmlMeta.addChild(
            name: Xml2.lastTopVisibleGroup,
            value: lastTopVisibleGroupUUID.base64EncodedString())
        
        if let xmlCustomIcons = customIconsToXml(
            formatVersion: formatVersion,
            timeFormatter: timeFormatter)
        {
            xmlMeta.addChild(xmlCustomIcons)
        }
        
        xmlMeta.addChild(customData.toXml(timeFormatter: timeFormatter))
        return xmlMeta
    }

    internal func customIconsToXml(
        formatVersion: Database2.FormatVersion,
        timeFormatter: Database2XMLTimeFormatter
    ) -> AEXMLElement? {
        if customIcons.isEmpty {
            return nil
        } else {
            let xmlCustomIcons = AEXMLElement(name: Xml2.customIcons)
            for customIcon in customIcons {
                xmlCustomIcons.addChild(
                    customIcon.toXml(formatVersion: formatVersion, timeFormatter: timeFormatter)
                )
            }
            return xmlCustomIcons
        }
    }
    
    internal func binariesToXml(streamCipher: StreamCipher) throws -> AEXMLElement? {
        if database.binaries.isEmpty {
            Logger.mainLog.trace("No binaries in Meta")
            return nil
        } else {
            Logger.mainLog.trace("Generating XML: meta binaries")
            let xmlBinaries = AEXMLElement(name: Xml2.binaries)
            for binaryID in database.binaries.keys.sorted() {
                let binary = database.binaries[binaryID]! 
                xmlBinaries.addChild(try binary.toXml(streamCipher: streamCipher))
            }
            return xmlBinaries
        }
    }
    
    func setAllTimestamps(to time: Date) {
        settingsChangedTime = time
        databaseNameChangedTime = time
        databaseDescriptionChangedTime = time
        defaultUserNameChangedTime = time
        masterKeyChangedTime = time
        recycleBinChangedTime = time
        entryTemplatesGroupChangedTime = time
    }
    
    func addCustomIcon(_ icon: CustomIcon2) {
        customIcons.append(icon)
    }
    
    func deleteCustomIcon(uuid: UUID) {
        customIcons.removeAll(where: { $0.uuid == uuid })
    }
}
