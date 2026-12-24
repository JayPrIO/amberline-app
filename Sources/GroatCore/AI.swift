import Foundation

public struct ModelRef: Codable, Sendable, Hashable { public enum Host: String, Codable, Sendable, CaseIterable { case local, anthropic, openai, custom }; public var host: Host, name: String
    public init(_ h: Host, _ n: String) { host = h; name = n }
    public var label: String { host == .local ? name : "\(name) (cloud)" } }

public struct CatalogModel: Sendable, Identifiable { public var id: String { name }; public var name, title, note: String, gb, ram: Double, tested: Bool }

/// The bundled Ollama (MIT). It starts only when needed, listens on this Mac only, and stops with the app.
/// Each start uses a free port the system picks, so another program cannot be waiting there to read prompts or answer them.
public actor LocalAI {
    public static let shared = LocalAI()
    /// Tested ones wrote real reports that passed the source checks. Times are per report on an M5 Max.
    public static let catalog = [
        CatalogModel(name: "gemma4:e4b", title: "Gemma 4 E4B", note: "Fastest: a report in about 15 seconds.", gb: 9.5, ram: 16, tested: true),
        CatalogModel(name: "gemma4:12b", title: "Gemma 4 12B", note: "Smallest download, better wording, about 35 seconds.", gb: 7.7, ram: 16, tested: true),
        CatalogModel(name: "gemma4:26b", title: "Gemma 4 26B", note: "The best reasoning of those tested, about 25 seconds.", gb: 16.2, ram: 32, tested: true),
        CatalogModel(name: "gpt-oss:20b", title: "GPT-OSS 20B", note: "Careful but slow, 4 to 5 minutes.", gb: 13.8, ram: 24, tested: true),
        CatalogModel(name: "qwen3.6:35b", title: "Qwen 3.6 35B", note: "Largest. Not tested in this app.", gb: 22.6, ram: 48, tested: false)]
    public static var memoryGB: Double { Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824 }
    public static var suggested: CatalogModel? { catalog.last { $0.tested && $0.name.hasPrefix("gemma") && $0.ram <= memoryGB.rounded(.up) + 1 } }

    private var proc: Process?, base = "", starting: Task<String, Error>?, users = 0, idle: Task<Void, Never>?
    static var binary: URL { let a = Paths.resources.appendingPathComponent("ai/ollama"); return FileManager.default.fileExists(atPath: a.path) ? a : Paths.resources.deletingLastPathComponent().appendingPathComponent("build/ai/ollama") }
    private static func answers(_ base: String) async -> Bool { (try? await Net.data(URL(string: base + "/api/version")!, timeout: 2)) != nil }
    static func freePort() -> UInt16? {
        let s = socket(AF_INET, SOCK_STREAM, 0); guard s >= 0 else { return nil }; defer { close(s) }
        var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_addr.s_addr = inet_addr("127.0.0.1"); var n = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ok = withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, n) == 0 && getsockname(s, $0, &n) == 0 } }
        return ok ? UInt16(bigEndian: a.sin_port) : nil
    }
    /// The running engine's address, starting it first if needed. Callers that arrive together share one start.
    private func start() async throws -> String {
        if let starting { return try await starting.value }
        let t = Task { try await launch() }; starting = t; defer { starting = nil }; return try await t.value
    }
    private func launch() async throws -> String {
        if let proc, proc.isRunning, await Self.answers(base) { return base }
        proc?.terminate(); Self.cleanUp(); guard let port = Self.freePort() else { throw FeedError("The local AI engine could not get a port") }
        let p = Process(); p.executableURL = Self.binary; p.arguments = ["serve"]; let home = Paths.file("ai/x").deletingLastPathComponent()
        p.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin", "TMPDIR": NSTemporaryDirectory(), "OLLAMA_HOST": "127.0.0.1:\(port)", "OLLAMA_MODELS": Paths.file("models/x").deletingLastPathComponent().path, "OLLAMA_CONTEXT_LENGTH": "24576", "OLLAMA_NUM_PARALLEL": "1", "OLLAMA_KEEP_ALIVE": "3m", "OLLAMA_NOHISTORY": "1"]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        try p.run(); proc = p; base = "http://127.0.0.1:\(port)"; try? "\(p.processIdentifier)".write(to: Paths.file("ai/pid"), atomically: true, encoding: .utf8)
        for _ in 0..<80 { let up = await Self.answers(base); if !p.isRunning { break }; if up { return base }; try await Task.sleep(for: .milliseconds(250)) }
        throw FeedError("The local AI engine did not start")
    }
    /// Stops a leftover engine from a crash, but only if that process really is our copy.
    static func cleanUp() { guard let s = try? String(contentsOf: Paths.file("ai/pid"), encoding: .utf8), let pid = Int32(s) else { return }; var b = [CChar](repeating: 0, count: 4096); if proc_pidpath(pid, &b, 4096) > 0, String(cString: b) == binary.path { kill(pid, SIGTERM); usleep(400_000) }; try? FileManager.default.removeItem(at: Paths.file("ai/pid")) }
    /// Keeps the engine running while `f` works, then stops it after a minute of quiet.
    public func use<T: Sendable>(_ f: @Sendable (String) async throws -> T) async throws -> T { idle?.cancel(); users += 1; defer { users -= 1; if users == 0 { idle = Task { try? await Task.sleep(for: .seconds(60)); if !Task.isCancelled { self.stopIfIdle() } } } }; return try await f(try await start()) }
    private func stopIfIdle() { if users == 0 { stop() } }
    public func stop() { proc?.terminate(); proc = nil; try? FileManager.default.removeItem(at: Paths.file("ai/pid")) }

    public struct Installed: Sendable, Identifiable { public var id: String { name }; public var name: String, bytes: Double }
    public func installed() async throws -> [Installed] { try await use { b in try await Net.json(b + "/api/tags")["models"].array.compactMap { m in m["name"].string.map { Installed(name: $0, bytes: m["size"].double ?? 0) } }.sorted { $0.name < $1.name } } }
    /// What is on disk, without starting the engine.
    public nonisolated func onDisk() -> Set<String> { let r = Paths.file("models/manifests/registry.ollama.ai/library/x").deletingLastPathComponent(), fm = FileManager.default; return Set(((try? fm.contentsOfDirectory(atPath: r.path)) ?? []).filter { !$0.hasPrefix(".") && $0 != "x" }.flatMap { m in ((try? fm.contentsOfDirectory(atPath: r.appendingPathComponent(m).path)) ?? []).filter { !$0.hasPrefix(".") }.map { "\(m):\($0)" } }) }
    public func remove(_ n: String) async throws { try await use { b in var r = URLRequest(url: URL(string: b + "/api/delete")!); r.httpMethod = "DELETE"; r.httpBody = try JSONSerialization.data(withJSONObject: ["model": n]); let (_, p) = try await Net.session.data(for: r); guard (p as? HTTPURLResponse)?.statusCode == 200 else { throw FeedError("Could not delete \(n)") } } }
    public func pull(_ n: String, progress: @escaping @Sendable (Double, String) -> Void) async throws {
        try await use { b in var r = URLRequest(url: URL(string: b + "/api/pull")!, timeoutInterval: 3600); r.httpMethod = "POST"; r.httpBody = try JSONSerialization.data(withJSONObject: ["model": n]); let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 600; c.timeoutIntervalForResource = 86400
            let (bytes, _) = try await URLSession(configuration: c).bytes(for: r); var tot: [String: (Double, Double)] = [:], ok = false
            for try await l in bytes.lines { let j = try JSON(data: Data(l.utf8)); if let e = j["error"].string { throw FeedError(e.contains("not exist") || e.contains("not found") ? "There is no model called \(n)" : "Download failed: \(e.prefix(140))") }
                if let d = j["digest"].string, let t = j["total"].double { tot[d] = (j["completed"].double ?? 0, t); let a = tot.values.reduce(0) { $0 + $1.0 }, z = tot.values.reduce(0) { $0 + $1.1 }; progress(a / max(z, 1), "\(Fmt.num(a / 1e9, 1)) of \(Fmt.num(z / 1e9, 1)) GB") } else if let s = j["status"].string { if s == "success" { ok = true }; if s.contains("verifying") { progress(1, "Checking the download") } } }
            if !ok { throw FeedError("The download stopped early. Start it again to continue where it left off.") } } }
}

/// One question to whichever model is chosen. With a schema, the answer is JSON.
public enum AI {
    public static func keyName(_ h: ModelRef.Host) -> String { "ai-" + h.rawValue }
    public static func ask(_ m: ModelRef, system: String, user: String, schema: String? = nil, customURL: String = "") async throws -> String {
        switch m.host {
        case .local:
            var b: [String: Any] = ["model": m.name, "stream": false, "options": ["num_ctx": 24576, "temperature": schema == nil ? 0.7 : 0.2, "num_predict": 6000], "messages": [["role": "system", "content": system], ["role": "user", "content": user]]]; if schema != nil { b["format"] = slot }; if !m.name.hasPrefix("gpt-oss") { b["think"] = false }      // otherwise some models spend the whole answer thinking
            let body = try pack(b, schema); let j = try await LocalAI.shared.use { u in try JSON(data: await Net.data(URL(string: u + "/api/chat")!, body: body, timeout: 900, session: slow)) }
            guard let t = j["message"]["content"].string, !t.isEmpty else { throw FeedError("The model gave an empty answer") }; return t
        case .anthropic:
            guard let k = Keychain.get(keyName(.anthropic)) else { throw FeedError("Add your Anthropic API key in Settings") }
            var b: [String: Any] = ["model": m.name, "max_tokens": 16000, "system": system, "messages": [["role": "user", "content": user]]]; if schema != nil { b["output_config"] = ["format": ["type": "json_schema", "schema": slot]] }
            let j = try JSON(data: await Net.data(URL(string: "https://api.anthropic.com/v1/messages")!, headers: ["x-api-key": k, "anthropic-version": "2026-10-21", "User-Agent": "Groat"], body: pack(b, schema), timeout: 600, session: slow))
            if let r = j["stop_reason"].string, r != "end_turn", r != "stop_sequence" { throw FeedError(r == "max_tokens" ? "The answer was cut off" : "The model stopped early (\(r))") }
            let t = j["content"].array.filter { $0["type"].string == "text" }.compactMap { $0["text"].string }.joined(); guard !t.isEmpty else { throw FeedError("The model gave an empty answer") }; return t
        case .openai, .custom:
            let k = Keychain.get(keyName(m.host)); if m.host == .openai, k == nil { throw FeedError("Add your OpenAI API key in Settings") }
            let base = m.host == .openai ? "https://api.openai.com/v1" : customURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")); guard let u = URL(string: base + "/chat/completions"), let host = u.host, u.scheme == "https" || (u.scheme == "http" && ["localhost", "127.0.0.1"].contains(host)) else { throw FeedError("The custom address must start with https://") }
            var b: [String: Any] = ["model": m.name, "messages": [["role": "system", "content": system], ["role": "user", "content": user]]]; if schema != nil { b["response_format"] = ["type": "json_schema", "json_schema": ["name": "answer", "strict": true, "schema": slot]] }
            let j = try JSON(data: await Net.data(u, headers: ["User-Agent": "Groat"].merging(k.map { ["Authorization": "Bearer \($0)"] } ?? [:]) { $1 }, body: pack(b, schema), timeout: 600, session: slow))
            guard let t = j["choices"][0]["message"]["content"].string, !t.isEmpty else { throw FeedError("The model gave an empty answer") }; return t
        } }
    static let slow: URLSession = { let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 900; c.timeoutIntervalForResource = 1800; return URLSession(configuration: c) }()
    /// Schemas travel as text, because field order matters: a model must give its reasons before its verdict, and dictionaries have no order.
    static let slot = "@@schema@@"
    static func pack(_ b: [String: Any], _ schema: String?) throws -> Data { let d = try JSONSerialization.data(withJSONObject: b); guard let schema else { return d }; return Data(String(decoding: d, as: UTF8.self).replacingOccurrences(of: "\"\(slot)\"", with: schema).utf8) }
}
