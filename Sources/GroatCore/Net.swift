import Foundation

public struct FeedError: LocalizedError, Sendable { public let text: String; public init(_ t: String) { text = t }; public var errorDescription: String? { text } }

/// Loosely typed JSON, for APIs whose answers we only partly need.
public struct JSON: @unchecked Sendable {
    public let raw: Any?; public init(_ r: Any?) { raw = r is NSNull ? nil : r }
    public init(data: Data) throws { self.init(try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) }
    public subscript(_ k: String) -> JSON { JSON((raw as? [String: Any])?[k]) }
    public subscript(_ i: Int) -> JSON { let a = raw as? [Any]; return JSON(a.flatMap { i >= 0 && i < $0.count ? $0[i] : nil }) }
    public var array: [JSON] { (raw as? [Any])?.map(JSON.init) ?? [] }
    public var dict: [String: JSON] { (raw as? [String: Any])?.mapValues(JSON.init) ?? [:] }
    public var string: String? { raw as? String ?? (raw as? NSNumber)?.stringValue }
    public var double: Double? { let v = (raw as? NSNumber)?.doubleValue ?? (raw as? String).flatMap(Double.init); return v.flatMap { $0.isFinite && abs($0) < 1e18 ? $0 : nil } }      // anything larger is a broken feed, and would not fit in an Int
    public var int: Int? { double.map { Int($0) } }
    public var bool: Bool? { (raw as? NSNumber)?.boolValue }
    public var exists: Bool { raw != nil }
}

public enum Net {
    /// Browser-like, because several free feeds refuse unknown clients. No personal details are ever added.
    public static let agent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
    public static let session: URLSession = { let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 20; c.timeoutIntervalForResource = 60; c.httpMaximumConnectionsPerHost = 8; c.requestCachePolicy = .reloadIgnoringLocalCacheData; return URLSession(configuration: c) }()
    public static func url(_ s: String, _ q: [String: String] = [:]) -> URL { var c = URLComponents(string: s)!; if !q.isEmpty { c.queryItems = q.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }; c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B") }; return c.url! }
    public static func data(_ u: URL, headers: [String: String] = [:], body: Data? = nil, timeout: Double = 20, session: URLSession = Net.session) async throws -> Data {
        var r = URLRequest(url: u, timeoutInterval: timeout); r.setValue(agent, forHTTPHeaderField: "User-Agent"); headers.forEach { r.setValue($1, forHTTPHeaderField: $0) }
        if let body { r.httpMethod = "POST"; r.httpBody = body; if headers["Content-Type"] == nil { r.setValue("application/json", forHTTPHeaderField: "Content-Type") } }
        let (d, p) = try await session.data(for: r); let c = (p as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(c) else { throw FeedError("\(u.host ?? "server") answered \(c)") }      // host only: addresses can hold keys
        return d
    }
    public static func json(_ s: String, _ q: [String: String] = [:], headers: [String: String] = [:], body: [String: Any]? = nil) async throws -> JSON {
        try JSON(data: await data(url(s, q), headers: headers, body: body.map { try JSONSerialization.data(withJSONObject: $0) })) }
    /// Runs work on many items, a few at a time, and keeps what succeeds.
    public static func each<T: Sendable, R: Sendable>(_ items: [T], width: Int, _ f: @escaping @Sendable (T) async throws -> R) async -> [R] {
        await withTaskGroup(of: R?.self) { g in var it = items.makeIterator(), out: [R] = []
            for _ in 0..<width { if let x = it.next() { g.addTask { try? await f(x) } } }
            for await r in g { if let r { out.append(r) }; if !Task.isCancelled, let x = it.next() { g.addTask { try? await f(x) } } }
            return out } }
}

/// Everything the app saves sits in one folder, so it is easy to find and to delete.
public enum Paths {
    public static let support: URL = { let o = ProcessInfo.processInfo.environment["GROAT_HOME"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Groat"); try? FileManager.default.createDirectory(at: o, withIntermediateDirectories: true); return o }()
    public static func file(_ n: String) -> URL { let u = support.appendingPathComponent(n); try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); return u }
    /// Bundled files: inside the app, or ./Resources when a test runs from the project folder.
    public static let resources: URL = { if let r = Bundle.main.resourceURL, FileManager.default.fileExists(atPath: r.appendingPathComponent("scanner-model.txt").path) { return r }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources") }()
    public static func save<T: Encodable>(_ v: T, _ n: String) { if let d = try? JSONEncoder().encode(v) { try? d.write(to: file(n), options: .atomic) } }
    public static func load<T: Decodable>(_ t: T.Type, _ n: String) -> T? { (try? Data(contentsOf: file(n))).flatMap { try? JSONDecoder().decode(t, from: $0) } }
    public static func age(_ n: String) -> Double { ((try? FileManager.default.attributesOfItem(atPath: file(n).path))?[.modificationDate] as? Date).map { -$0.timeIntervalSinceNow } ?? .infinity }
}

/// API keys live in the Mac's Keychain, never in files or logs.
public enum Keychain {
    static let service = "io.jaypr.groat.keys"
    static func q(_ k: String) -> [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: k] }
    public static func get(_ k: String) -> String? { var o: AnyObject?; var a = q(k); a[kSecReturnData as String] = true; return SecItemCopyMatching(a as CFDictionary, &o) == errSecSuccess ? (o as? Data).flatMap { String(data: $0, encoding: .utf8) } : nil }
    @discardableResult public static func set(_ k: String, _ v: String) -> Bool { 
        if v.isEmpty { SecItemDelete(q(k) as CFDictionary); return true }
        // Changed in place, so a failed save never loses the key that was there.
        let new: [String: Any] = [kSecValueData as String: Data(v.utf8), kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly], s = SecItemUpdate(q(k) as CFDictionary, new as CFDictionary)
        return s == errSecItemNotFound ? SecItemAdd(q(k).merging(new) { $1 } as CFDictionary, nil) == errSecSuccess : s == errSecSuccess }
}
