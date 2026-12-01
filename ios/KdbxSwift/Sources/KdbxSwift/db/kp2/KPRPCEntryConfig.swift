import Foundation

/// How closely a requested URL must match an entry's URL. The raw values are the names stored in vault files.
public enum KPRPCMatchAccuracy: String {
    case exact = "Exact"
    case hostname = "Hostname"
    case domain = "Domain"
}

/// The part of an entry's Kee configuration (`KPRPC JSON`) that URL matching needs. Read-only: nothing here writes to
/// the entry.
///
/// Reading follows KeePassRPC and the Kee Vault 2 app: a v2 configuration (custom data) is used first, then a v1 one
/// (string field). When neither can be read the entry has no configuration at all, which is not the same as a
/// configuration that does not name a method (see `urlMatchMethod`).
public struct KPRPCEntryConfig: Equatable {
    /// The configuration of an entry that has none, or none that can be read.
    public static let unconfigured = KPRPCEntryConfig(hide: false, altUrls: [], blockedUrls: [], urlMatchMethod: nil)

    public static let customDataKey = "KPRPC JSON"

    /// True when the entry should not be offered to this client.
    public let hide: Bool

    /// Extra URLs the entry matches.
    public let altUrls: [String]

    /// URLs that stop the entry matching.
    public let blockedUrls: [String]

    /// The URL match method, or nil when there is no readable configuration and the database default applies.
    /// Any readable configuration gives a value: a missing or unknown method in it reads as `.domain`, and the
    /// database default is not used.
    public let urlMatchMethod: KPRPCMatchAccuracy?

    public init(hide: Bool, altUrls: [String], blockedUrls: [String], urlMatchMethod: KPRPCMatchAccuracy?) {
        self.hide = hide
        self.altUrls = altUrls
        self.blockedUrls = blockedUrls
        self.urlMatchMethod = urlMatchMethod
    }

    /// Reads the configuration of an entry: v2 custom data first, then the v1 string field, then `unconfigured`.
    public static func forEntry(_ entry: Entry2) -> KPRPCEntryConfig {
        if let json = entry.customData[customDataKey]?.value, let config = parseV2(json) {
            return config
        }
        if let json = entry.getField(customDataKey)?.value, let config = parseV1(json) {
            return config
        }
        return unconfigured
    }

    /// Parses a v2 configuration. Returns nil when it cannot be read.
    public static func parseV2(_ json: String) -> KPRPCEntryConfig? {
        guard let map = object(json) else { return nil }
        var hide = false
        var method: KPRPCMatchAccuracy?
        var foundUrlMatcher = false
        switch map["matcherConfigs"] {
        case nil, is NSNull:
            break
        case let matchers as [Any]:
            for item in matchers {
                if item is NSNull { continue }
                guard let matcher = item as? [String: Any] else { return nil }
                let type = matcher["matcherType"] as? String
                if type == "Hide" { hide = true }
                if type == "Url" && !foundUrlMatcher {
                    foundUrlMatcher = true
                    method = (matcher["urlMatchMethod"] as? String).flatMap(KPRPCMatchAccuracy.init(rawValue:))
                }
            }
        default:
            return nil
        }
        guard let altUrls = strings(map["altUrls"]), let blockedUrls = strings(map["blockedUrls"]) else {
            return nil
        }
        return KPRPCEntryConfig(hide: hide, altUrls: altUrls, blockedUrls: blockedUrls, urlMatchMethod: method ?? .domain)
    }

    /// Parses a v1 configuration. Returns nil when it cannot be read.
    public static func parseV1(_ json: String) -> KPRPCEntryConfig? {
        guard let map = object(json) else { return nil }
        guard let altUrls = strings(map["altURLs"]), let blockedUrls = strings(map["blockedURLs"]) else {
            return nil
        }
        let method: KPRPCMatchAccuracy
        if isTrue(map["blockHostnameOnlyMatch"]) {
            method = .exact
        } else if isTrue(map["blockDomainOnlyMatch"]) {
            method = .hostname
        } else {
            method = .domain
        }
        return KPRPCEntryConfig(hide: isTrue(map["hide"]), altUrls: altUrls, blockedUrls: blockedUrls, urlMatchMethod: method)
    }

    private static func object(_ json: String) -> [String: Any]? {
        guard !json.isEmpty else { return nil }
        return (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
    }

    /// Missing or null is empty. Anything else must be a list of strings.
    private static func strings(_ value: Any?) -> [String]? {
        switch value {
        case nil, is NSNull:
            return []
        case let list as [Any]:
            var result: [String] = []
            for item in list {
                guard let string = item as? String else { return nil }
                result.append(string)
            }
            return result
        default:
            return nil
        }
    }

    /// True only for a JSON `true`. JSONSerialization bridges numbers to NSNumber, and `1 as? Bool` succeeds, so the
    /// value must be a real boolean.
    private static func isTrue(_ value: Any?) -> Bool {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return false }
        return number.boolValue
    }
}
