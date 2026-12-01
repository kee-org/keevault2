import Foundation
import Logging

/// Adds URLs to the Kee configuration (`KPRPC JSON`) of an entry. Everything in the configuration other than the URL
/// list is kept as it was, including members this code does not know about.
public enum KPRPCEntryConfigEditor {
    /// The result of adding a URL to one configuration string.
    public enum Outcome: Equatable {
        /// The URL was added. Holds the new configuration.
        case added(String)
        /// The URL was already there. Nothing should be written.
        case alreadyPresent
        /// The configuration could not be edited. Nothing should be written.
        case failed
    }

    /// Adds `url` to the top-level list `listName` (`altUrls` for v2, `altURLs` for v1) of `json`. A missing or null
    /// list is created. Matching is by exact string, against the list and `rawURL`.
    public static func addUrl(_ url: String, toList listName: String, in json: String, rawURL: String) -> Outcome {
        guard var map = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else {
            return .failed
        }
        var list: [Any]
        switch map[listName] {
        case nil, is NSNull:
            list = []
        case let existing as [Any]:
            list = existing
        default:
            return .failed
        }
        if url == rawURL || list.contains(where: { ($0 as? String) == url }) {
            return .alreadyPresent
        }
        list.append(url)
        map[listName] = list
        guard let text = serialise(map) else { return .failed }
        return .added(text)
    }

    /// The configuration for an entry that has none, with `url` as an extra URL. Domain is the default so it is left out.
    static func defaultConfig(url: String, method: KPRPCMatchAccuracy) -> String? {
        func field(_ path: String, _ type: String, _ matcher: String) -> [String: Any] {
            [
                "page": 1,
                "valuePath": path,
                "uuid": UUID().base64EncodedString(),
                "type": type,
                "matcherConfigs": [["matcherType": matcher]],
            ]
        }
        var urlMatcher: [String: Any] = ["matcherType": "Url"]
        if method != .domain {
            urlMatcher["urlMatchMethod"] = method.rawValue
        }
        let map: [String: Any] = [
            "version": 2,
            "authenticationMethods": ["password"],
            "matcherConfigs": [urlMatcher],
            "fields": [
                field("UserName", "Text", "UsernameDefaultHeuristic"),
                field("Password", "Password", "PasswordDefaultHeuristic"),
            ],
            "altUrls": [url],
        ]
        return serialise(map)
    }

    private static func serialise(_ map: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: map, options: [.withoutEscapingSlashes]) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }
}

extension Entry2 {
    /// Makes the entry match `url` as well, in every Kee configuration that other clients will really read. A
    /// configuration that cannot be read is never changed. A new configuration, for an entry that has none, names
    /// `defaultMatchAccuracy` (the database default) as its method so that adding the URL does not change how the entry
    /// matches. Returns true if the entry changed.
    @discardableResult
    func addKeeUrl(_ url: String, defaultMatchAccuracy: KPRPCMatchAccuracy) -> Bool {
        let key = KPRPCEntryConfig.customDataKey
        let storedV2 = customData[key]?.value
        let storedV1 = getField(key)?.value
        let readableV2 = storedV2.flatMap { KPRPCEntryConfig.parseV2($0) } != nil
        let readableV1 = storedV1.flatMap { KPRPCEntryConfig.parseV1($0) } != nil

        if storedV2 == nil && storedV1 == nil {
            if rawURL == url {
                return false
            }
            if rawURL.isEmpty {
                rawURL = url
                return true
            }
            guard let json = KPRPCEntryConfigEditor.defaultConfig(url: url, method: defaultMatchAccuracy) else {
                Logger.mainLog.warning("Could not create entry configuration")
                return false
            }
            customData[key] = CustomData2.Item(value: json, lastModificationTime: nil)
            return true
        }

        if !readableV2 && !readableV1 {
            if rawURL.isEmpty {
                rawURL = url
                return true
            }
            Logger.mainLog.warning("Entry configuration is unreadable so a URL was not added to it")
            return false
        }

        var changed = false
        if readableV2, let json = storedV2 {
            switch KPRPCEntryConfigEditor.addUrl(url, toList: "altUrls", in: json, rawURL: rawURL) {
            case .added(let newJson):
                customData[key] = CustomData2.Item(value: newJson, lastModificationTime: nil)
                changed = true
            case .alreadyPresent:
                break
            case .failed:
                Logger.mainLog.warning("Could not add a URL to the entry configuration")
            }
        }
        if readableV1, let json = storedV1 {
            switch KPRPCEntryConfigEditor.addUrl(url, toList: "altURLs", in: json, rawURL: rawURL) {
            case .added(let newJson):
                setField(name: key, value: newJson, isProtected: true)
                changed = true
            case .alreadyPresent:
                break
            case .failed:
                Logger.mainLog.warning("Could not add a URL to the entry configuration")
            }
        }
        return changed
    }
}
