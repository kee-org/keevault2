import Foundation

/// The database-wide URL matching settings, from the `KeePassRPC.Config` Meta custom data item. Read-only: nothing
/// here writes the item.
public struct KPRPCDatabaseSettings: Equatable {
    public static let customDataKey = "KeePassRPC.Config"

    /// What an unreadable or missing configuration means.
    public static let defaults = KPRPCDatabaseSettings(defaultMatchAccuracy: .domain, matchAccuracyOverrides: [:])

    /// The method for entries that have no configuration of their own.
    public let defaultMatchAccuracy: KPRPCMatchAccuracy

    /// Methods for particular requested sites, keyed by lowercase registrable domain. They win over the entry's method.
    public let matchAccuracyOverrides: [String: KPRPCMatchAccuracy]

    public init(defaultMatchAccuracy: KPRPCMatchAccuracy, matchAccuracyOverrides: [String: KPRPCMatchAccuracy]) {
        self.defaultMatchAccuracy = defaultMatchAccuracy
        self.matchAccuracyOverrides = matchAccuracyOverrides
    }

    /// Reads the settings of a database. Anything that cannot be read gives `defaults`.
    public static func forDatabase(_ database: Database) -> KPRPCDatabaseSettings {
        guard let json = (database as? Database2)?.metaCustomDataValue(forKey: customDataKey) else {
            return defaults
        }
        return parse(json)
    }

    /// Parses the stored JSON. Invalid JSON, or a configuration whose override list is not an object, gives
    /// `defaults`. Single values that are unknown or have the wrong type are ignored.
    public static func parse(_ json: String) -> KPRPCDatabaseSettings {
        guard let map = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else {
            return defaults
        }
        let rawOverrides: [String: Any]
        switch map["matchedURLAccuracyOverrides"] {
        case nil, is NSNull:
            rawOverrides = [:]
        case let object as [String: Any]:
            rawOverrides = object
        default:
            return defaults
        }
        var overrides: [String: KPRPCMatchAccuracy] = [:]
        for (domain, value) in rawOverrides {
            if let name = value as? String, let method = KPRPCMatchAccuracy(rawValue: name) {
                overrides[domain.lowercased()] = method
            }
        }
        let method = (map["defaultMatchAccuracy"] as? String).flatMap(KPRPCMatchAccuracy.init(rawValue:)) ?? .domain
        return KPRPCDatabaseSettings(defaultMatchAccuracy: method, matchAccuracyOverrides: overrides)
    }

    /// The same settings with each override domain in lowercase punycode, as requests have it. Do this once per list.
    public func normalised(_ resolver: KPRPCHostResolver) -> KPRPCDatabaseSettings {
        var converted: [String: KPRPCMatchAccuracy] = [:]
        for (domain, method) in matchAccuracyOverrides {
            converted[resolver.normalise(domain)] = method
        }
        return KPRPCDatabaseSettings(defaultMatchAccuracy: defaultMatchAccuracy, matchAccuracyOverrides: converted)
    }
}
