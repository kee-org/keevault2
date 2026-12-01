import Foundation

/// How a URL in an entry matched a request.
public enum KPRPCUrlMatch: Equatable {
    /// The hosts are the same.
    case host
    /// The registrable domains are the same.
    case domain
}

/// Host handling that needs libraries only the app extension links. Both closures are only given non-IP hosts.
public struct KPRPCHostResolver {
    /// The lowercase punycode form of a host with non-ASCII characters, or nil if it cannot be made. Never called
    /// for hosts that are already ASCII.
    public let asciiHost: (String) -> String?
    /// The registrable domain (punycode) of a host given in its punycode form, or nil.
    public let registrableDomain: (String) -> String?

    public init(asciiHost: @escaping (String) -> String?, registrableDomain: @escaping (String) -> String?) {
        self.asciiHost = asciiHost
        self.registrableDomain = registrableDomain
    }

    /// Lowercase and, for non-ASCII hosts, punycode. A host that cannot be converted stays lowercase.
    func normalise(_ host: String) -> String {
        let lower = host.lowercased()
        if lower.utf8.allSatisfy({ $0 < 0x80 }) { return lower }
        return asciiHost(lower)?.lowercased() ?? lower
    }
}

/// A site or app that autofill was asked for, from one service identifier.
public struct KPRPCUrlRequest: Equatable {
    /// The identifier as given, if it was a URL.
    public let originalUrl: String?
    /// Lowercase. `https` when the identifier was a domain, as its scheme is not known.
    public let scheme: String
    /// Lowercase punycode, without IPv6 brackets.
    public let host: String
    public let port: Int?
    /// Percent-encoded. Empty when the identifier had none (always so for a domain).
    public let path: String
    /// Lowercase, punycode. Nil for IP addresses and when the host has none.
    public let registrableDomain: String?

    public var isUrl: Bool { originalUrl != nil }

    /// Makes a request from a service identifier. Returns nil for a URL with no host.
    public static func make(
        identifier: String,
        isUrl: Bool,
        resolver: KPRPCHostResolver
    ) -> KPRPCUrlRequest? {
        func domain(_ parsed: KPRPCParsedUrl) -> String? {
            guard !parsed.isIp, let found = resolver.registrableDomain(parsed.host), !found.isEmpty else { return nil }
            return found.lowercased()
        }
        if isUrl {
            guard let parsed = KPRPCParsedUrl.parse(identifier, anyScheme: true, resolver: resolver), let scheme = parsed.scheme else {
                return nil
            }
            return KPRPCUrlRequest(
                originalUrl: identifier, scheme: scheme, host: parsed.host, port: parsed.port, path: parsed.path,
                registrableDomain: domain(parsed))
        }
        let text = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsed: KPRPCParsedUrl?
        if text.contains("://") {
            parsed = KPRPCParsedUrl.parse(text, anyScheme: true, resolver: resolver)
        } else {
            parsed = KPRPCParsedUrl.parse(authority: text, resolver: resolver)
        }
        guard let found = parsed else {
            return KPRPCUrlRequest(
                originalUrl: nil, scheme: "https", host: text.lowercased(), port: nil, path: "", registrableDomain: nil)
        }
        return KPRPCUrlRequest(
            originalUrl: nil, scheme: "https", host: found.host, port: found.port, path: "",
            registrableDomain: domain(found))
    }
}

/// Matching of entries against autofill requests. Equality only, never substring, so `bank.com` does not match
/// `evilbank.com`.
public enum KPRPCUrlMatcher {
    /// The method to use for an entry and request: the database override for the request's registrable domain, else the
    /// entry's own method, else the database default.
    public static func method(
        for config: KPRPCEntryConfig,
        request: KPRPCUrlRequest,
        settings: KPRPCDatabaseSettings
    ) -> KPRPCMatchAccuracy {
        if let domain = request.registrableDomain, let found = settings.matchAccuracyOverrides[domain] {
            return found
        }
        return config.urlMatchMethod ?? settings.defaultMatchAccuracy
    }

    /// How the URL of an entry matches a request, or nil if it does not. A URL that is empty, is not http or https,
    /// or cannot be parsed never matches.
    public static func classify(
        entryUrl: String,
        request: KPRPCUrlRequest,
        method: KPRPCMatchAccuracy,
        resolver: KPRPCHostResolver
    ) -> KPRPCUrlMatch? {
        guard let parsed = KPRPCParsedUrl.parse(entryUrl, resolver: resolver) else { return nil }
        return classify(parsed, request: request, method: method, resolver: resolver)
    }

    static func classify(
        _ entry: KPRPCParsedUrl,
        request: KPRPCUrlRequest,
        method: KPRPCMatchAccuracy,
        resolver: KPRPCHostResolver
    ) -> KPRPCUrlMatch? {
        // A secure URL in an entry is never offered to an insecure version of the site.
        if request.scheme == "http" && entry.scheme == "https" { return nil }

        switch method {
        case .exact:
            // An entry URL with no scheme matches any scheme. Ports are ignored.
            guard entry.host == request.host else { return nil }
            guard request.isUrl else { return .host }
            guard entry.scheme == nil || entry.scheme == request.scheme else { return nil }
            if request.path.isEmpty { return .host }
            return (entry.path.isEmpty ? "/" : entry.path) == request.path ? .host : nil
        case .hostname:
            return entry.host == request.host ? .host : nil
        case .domain:
            if entry.host == request.host { return .host }
            guard !entry.isIp, let requested = request.registrableDomain else { return nil }
            let found = entry.registrableDomain(resolver) ?? entry.host
            return found == requested ? .domain : nil
        }
    }

    /// The priority of an entry for the requests, and the server to show. Lower is better: for the request at index
    /// i, a host match is 2i+1 and a domain match is 2i+2. 0 is an entry that has a URL but does not match or is
    /// blocked, and 1000 one with no usable URL. The server is the host or domain that matched, else the entry's
    /// first host.
    public static func priority(
        for entry: Entry2,
        requests: [KPRPCUrlRequest],
        settings: KPRPCDatabaseSettings,
        resolver: KPRPCHostResolver
    ) -> (priority: Int, server: String) {
        return priority(
            rawUrl: entry.rawURL, config: KPRPCEntryConfig.forEntry(entry), requests: requests, settings: settings,
            resolver: resolver)
    }

    public static func priority(
        rawUrl: String,
        config: KPRPCEntryConfig,
        requests: [KPRPCUrlRequest],
        settings: KPRPCDatabaseSettings,
        resolver: KPRPCHostResolver
    ) -> (priority: Int, server: String) {
        let urls = ([rawUrl] + config.altUrls).compactMap { KPRPCParsedUrl.parse($0, resolver: resolver) }
        guard let first = urls.first else { return (1000, "") }

        let methods = requests.map { method(for: config, request: $0, settings: settings) }
        if isBlocked(config, requests: requests, methods: methods, resolver: resolver) {
            return (0, first.host)
        }

        var best = Int.max
        var server = ""
        for (index, request) in requests.enumerated() {
            for url in urls {
                let match = classify(url, request: request, method: methods[index], resolver: resolver)
                switch match {
                case .host?:
                    // Nothing later can be better.
                    return (2 * index + 1, request.host)
                case .domain? where 2 * index + 2 < best:
                    best = 2 * index + 2
                    server = request.registrableDomain ?? request.host
                default:
                    break
                }
            }
            if best != Int.max { return (best, server) }
        }
        return (0, first.host)
    }

    /// True if any blocked URL of the entry matches any request, each under its own method.
    static func isBlocked(
        _ config: KPRPCEntryConfig,
        requests: [KPRPCUrlRequest],
        methods: [KPRPCMatchAccuracy],
        resolver: KPRPCHostResolver
    ) -> Bool {
        guard !config.blockedUrls.isEmpty else { return false }
        let blocked = config.blockedUrls.compactMap { KPRPCParsedUrl.parse($0, resolver: resolver) }
        for (index, request) in requests.enumerated() {
            for url in blocked
            where classify(url, request: request, method: methods[index], resolver: resolver) != nil {
                return true
            }
        }
        return false
    }

    /// The URL to store in an entry so that it matches `request` under `method`, or nil if there is none to store (the
    /// request is not http or https, or no valid URL can be made). Hostname includes a port that is not the default
    /// one. Exact uses the original URL when the request had one.
    public static func urlToSave(
        for request: KPRPCUrlRequest,
        method: KPRPCMatchAccuracy,
        resolver: KPRPCHostResolver
    ) -> String? {
        guard request.scheme == "http" || request.scheme == "https" else { return nil }
        let candidate: String
        if method == .exact, let original = request.originalUrl {
            candidate = original.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            let host = request.host.contains(":") ? "[\(request.host)]" : request.host
            var text = "\(request.scheme)://\(host)"
            if method == .hostname, let port = request.port, port != (request.scheme == "http" ? 80 : 443) {
                text += ":\(port)"
            }
            candidate = text
        }
        guard KPRPCParsedUrl.parse(candidate, resolver: resolver) != nil else { return nil }
        return candidate
    }
}

extension Entry2 {
    /// Makes the entry match the first request, unless one of its blocked URLs matches any request. The URL added
    /// suits the entry's method for that request. Returns true if the entry changed.
    @discardableResult
    public func addKeeUrl(
        for requests: [KPRPCUrlRequest],
        settings: KPRPCDatabaseSettings,
        resolver: KPRPCHostResolver
    ) -> Bool {
        guard let request = requests.first else { return false }
        let config = KPRPCEntryConfig.forEntry(self)
        let methods = requests.map { KPRPCUrlMatcher.method(for: config, request: $0, settings: settings) }
        if KPRPCUrlMatcher.isBlocked(config, requests: requests, methods: methods, resolver: resolver) {
            return false
        }
        guard let url = KPRPCUrlMatcher.urlToSave(for: request, method: methods[0], resolver: resolver) else {
            return false
        }
        // An entry that has no configuration yet gets one that keeps the database default as it is now.
        return addKeeUrl(url, defaultMatchAccuracy: settings.defaultMatchAccuracy)
    }
}

/// A URL read for matching only. Not a general URL parser: it understands just enough to compare hosts and paths the
/// same way on every OS version.
final class KPRPCParsedUrl {
    /// Lowercase, or nil when the text has none.
    let scheme: String?
    /// Lowercase punycode, without IPv6 brackets.
    let host: String
    let port: Int?
    /// Percent-encoded, without query or fragment. Empty if there is none.
    let path: String
    let isIp: Bool
    private var domain: String?
    private var domainLooked = false

    private init(scheme: String?, host: String, port: Int?, path: String) {
        self.scheme = scheme
        self.host = host
        self.port = port
        self.path = path
        isIp = KPRPCParsedUrl.isIpAddress(host)
    }

    /// The registrable domain of the host, looked up once. Nil for IP addresses.
    func registrableDomain(_ resolver: KPRPCHostResolver) -> String? {
        if !domainLooked {
            domainLooked = true
            if !isIp, let found = resolver.registrableDomain(host), !found.isEmpty { domain = found.lowercased() }
        }
        return domain
    }

    /// Parses an http or https URL, with or without the scheme. With `anyScheme` the scheme is required and can be
    /// anything.
    static func parse(_ string: String, anyScheme: Bool = false, resolver: KPRPCHostResolver) -> KPRPCParsedUrl? {
        let text = string.trimmingCharacters(in: .whitespacesAndNewlines)
        var rest = Substring(text)
        var scheme: String?
        if let separator = text.range(of: "://") {
            let name = text[..<separator.lowerBound].lowercased()
            if isScheme(name) {
                guard anyScheme || name == "http" || name == "https" else { return nil }
                scheme = name
                rest = text[separator.upperBound...]
            }
        }
        if anyScheme && scheme == nil { return nil }

        let authorityEnd = rest.firstIndex(where: { "/?#".contains($0) }) ?? rest.endIndex
        guard let (host, port) = parseAuthority(String(rest[..<authorityEnd]), allowUserInfo: scheme != nil) else {
            return nil
        }
        var path = ""
        if authorityEnd < rest.endIndex, rest[authorityEnd] == "/" {
            let raw = rest[authorityEnd...].prefix(while: { $0 != "?" && $0 != "#" })
            path = String(raw).addingPercentEncoding(withAllowedCharacters: pathCharacters) ?? String(raw)
        }
        return KPRPCParsedUrl(scheme: scheme, host: resolver.normalise(host), port: port, path: path)
    }

    /// Parses `host`, `host:port`, `[ipv6]` or `[ipv6]:port` (also a bare IPv6 address).
    static func parse(authority text: String, resolver: KPRPCHostResolver) -> KPRPCParsedUrl? {
        guard let (host, port) = parseAuthority(text, allowUserInfo: false) else { return nil }
        return KPRPCParsedUrl(scheme: nil, host: resolver.normalise(host), port: port, path: "")
    }

    /// User information is only understood after a scheme, so `mailto:a@b.com` is not taken for a host.
    private static func parseAuthority(_ authority: String, allowUserInfo: Bool) -> (String, Int?)? {
        var text = Substring(authority)
        if let at = text.lastIndex(of: "@") {
            guard allowUserInfo else { return nil }
            text = text[text.index(after: at)...]
        }
        guard !text.isEmpty else { return nil }

        let host: String
        var portText: Substring?
        if text.hasPrefix("[") {
            guard let close = text.firstIndex(of: "]") else { return nil }
            host = String(text[text.index(after: text.startIndex)..<close])
            guard isIPv6(host) else { return nil }
            let after = text[text.index(after: close)...]
            if after.hasPrefix(":") {
                portText = after.dropFirst()
            } else if !after.isEmpty {
                return nil
            }
        } else if isIPv6(String(text)) {
            host = String(text)
        } else {
            let parts = text.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
            guard parts.count <= 2 else { return nil }
            host = String(parts[0])
            if parts.count == 2 { portText = parts[1] }
            guard isHostName(host) else { return nil }
        }

        var port: Int?
        if let digits = portText, !digits.isEmpty {
            guard digits.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(digits), number <= 65535 else {
                return nil
            }
            port = number
        }
        return (host.lowercased(), port)
    }

    private static let pathCharacters: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.insert(charactersIn: "%")
        return set
    }()

    private static let forbiddenHostCharacters = CharacterSet(charactersIn: "/\\?#@[]<>\"`^{|}%")
        .union(.whitespacesAndNewlines).union(.controlCharacters)

    private static func isHostName(_ host: String) -> Bool {
        return !host.isEmpty && host.unicodeScalars.allSatisfy { !forbiddenHostCharacters.contains($0) }
    }

    private static func isScheme(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first, first.isASCII, CharacterSet.letters.contains(first) else {
            return false
        }
        return name.unicodeScalars.allSatisfy {
            $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "+-.".unicodeScalars.contains($0))
        }
    }

    static func isIPv4(_ host: String) -> Bool {
        var address = in_addr()
        return inet_pton(AF_INET, host, &address) == 1
    }

    static func isIPv6(_ host: String) -> Bool {
        var address = in6_addr()
        return inet_pton(AF_INET6, host, &address) == 1
    }

    /// IPv4 or IPv6, with or without brackets.
    static func isIpAddress(_ host: String) -> Bool {
        var bare = Substring(host)
        if bare.hasPrefix("[") && bare.hasSuffix("]") { bare = bare.dropFirst().dropLast() }
        return isIPv4(String(bare)) || isIPv6(String(bare))
    }
}
