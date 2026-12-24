import Foundation
import SQLite3

public struct Alert: Codable, Sendable, Identifiable, Equatable { public var id: Int, ts: Double, page, kind, text: String }

/// What the app records itself: alerts, order book history and liquidations.
public final class Store: @unchecked Sendable {
    public static let shared = Store(Paths.file("groat.sqlite").path)
    private var db: OpaquePointer?; private let lock = NSLock()
    public init(_ path: String) { sqlite3_open(path, &db); sqlite3_busy_timeout(db, 3000)
        for q in ["PRAGMA journal_mode=WAL", "CREATE TABLE IF NOT EXISTS alerts(id INTEGER PRIMARY KEY, ts REAL, page TEXT, kind TEXT, text TEXT, key TEXT UNIQUE)", "CREATE TABLE IF NOT EXISTS book(ts INTEGER PRIMARY KEY, base INTEGER, bids BLOB, asks BLOB)", "CREATE TABLE IF NOT EXISTS liq(ts REAL, ex TEXT, side TEXT, price REAL, usd REAL, key TEXT PRIMARY KEY)", "CREATE INDEX IF NOT EXISTS liq_ts ON liq(ts)"] { sqlite3_exec(db, q, nil, nil, nil) } }
    static let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    private func bind(_ s: OpaquePointer?, _ a: [Any]) { for (i, v) in a.enumerated() { let n = Int32(i + 1); switch v { case let x as Int: sqlite3_bind_int64(s, n, Int64(x)); case let x as Double: sqlite3_bind_double(s, n, x); case let x as String: sqlite3_bind_text(s, n, x, -1, Self.copy); case let x as Data: _ = x.withUnsafeBytes { sqlite3_bind_blob(s, n, $0.baseAddress, Int32(x.count), Self.copy) }; default: sqlite3_bind_null(s, n) } } }
    @discardableResult private func query<T>(_ q: String, _ a: [Any] = [], _ f: (OpaquePointer) -> T) -> [T] { lock.lock(); defer { lock.unlock() }; var s: OpaquePointer?; guard sqlite3_prepare_v2(db, q, -1, &s, nil) == SQLITE_OK, let s else { return [] }; defer { sqlite3_finalize(s) }; bind(s, a); var o: [T] = []; while sqlite3_step(s) == SQLITE_ROW { o.append(f(s)) }; return o }
    private func changes(_ q: String, _ a: [Any]) -> Int { lock.lock(); defer { lock.unlock() }; var s: OpaquePointer?; guard sqlite3_prepare_v2(db, q, -1, &s, nil) == SQLITE_OK else { return 0 }; defer { sqlite3_finalize(s) }; bind(s, a); return sqlite3_step(s) == SQLITE_DONE ? Int(sqlite3_changes(db)) : 0 }
    static func text(_ s: OpaquePointer, _ i: Int32) -> String { sqlite3_column_text(s, i).map { String(cString: $0) } ?? "" }
    static func blob(_ s: OpaquePointer, _ i: Int32) -> Data { sqlite3_column_blob(s, i).map { Data(bytes: $0, count: Int(sqlite3_column_bytes(s, i))) } ?? Data() }

    public static let posted = Notification.Name("groat.alert")
    /// The same key never alerts twice, even after a restart.
    public func alert(_ page: String, _ kind: String, _ text: String, key: String? = nil) { let ts = Date().timeIntervalSince1970
        if changes("INSERT OR IGNORE INTO alerts(ts,page,kind,text,key) VALUES(?,?,?,?,?)", [ts, page, kind, text, key ?? UUID().uuidString]) == 1 { NotificationCenter.default.post(name: Self.posted, object: Alert(id: Int(ts * 1000), ts: ts, page: page, kind: kind, text: text)) } }
    public func alerts(_ n: Int = 100) -> [Alert] { query("SELECT id,ts,page,kind,text FROM alerts ORDER BY id DESC LIMIT ?", [n]) { Alert(id: Int(sqlite3_column_int64($0, 0)), ts: sqlite3_column_double($0, 1), page: Self.text($0, 2), kind: Self.text($0, 3), text: Self.text($0, 4)) } }
    public func clearAlerts() { _ = changes("DELETE FROM alerts", []) }

    public struct Snap: Sendable { public var ts, base: Int, bids, asks: [Float] }
    public func save(_ s: Snap) { func d(_ a: [Float]) -> Data { a.withUnsafeBytes { Data($0) } }; _ = changes("INSERT OR REPLACE INTO book VALUES(?,?,?,?)", [s.ts, s.base, d(s.bids), d(s.asks)]); if s.ts % 600 < 10 { _ = changes("DELETE FROM book WHERE ts<?", [s.ts - 14 * 86400]); _ = changes("DELETE FROM liq WHERE ts<?", [Double(s.ts - 30 * 86400)]) } }
    public func snaps(since: Int, thin: Bool) -> [Snap] { query("SELECT ts,base,bids,asks FROM book WHERE ts>=?" + (thin ? " AND ts%300<10" : "") + " ORDER BY ts", [since]) { s in func f(_ i: Int32) -> [Float] { Self.blob(s, i).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) } }; return Snap(ts: Int(sqlite3_column_int64(s, 0)), base: Int(sqlite3_column_int64(s, 1)), bids: f(2), asks: f(3)) } }
    public func bookSince() -> Int? { query("SELECT MIN(ts) FROM book") { sqlite3_column_type($0, 0) == SQLITE_NULL ? nil : Int(sqlite3_column_int64($0, 0)) }.first ?? nil }
    public func save(_ l: [Exchanges.Liquidation]) { for x in l { _ = changes("INSERT OR IGNORE INTO liq VALUES(?,?,?,?,?,?)", [x.ts, x.exchange, x.side.rawValue, x.price, x.usd, x.id]) } }
    public func liquidations(_ n: Int = 200) -> [Exchanges.Liquidation] { query("SELECT key,ts,ex,side,price,usd FROM liq ORDER BY ts DESC LIMIT ?", [n]) { Exchanges.Liquidation(id: Self.text($0, 0), ts: sqlite3_column_double($0, 1), exchange: Self.text($0, 2), side: Side(rawValue: Self.text($0, 3)) ?? .long, price: sqlite3_column_double($0, 4), usd: sqlite3_column_double($0, 5)) } }
    public func liquidated(last s: Double) -> [Side: Double] { Dictionary(uniqueKeysWithValues: query("SELECT side,SUM(usd) FROM liq WHERE ts>? GROUP BY side", [Date().timeIntervalSince1970 - s]) { (Side(rawValue: Self.text($0, 0)) ?? .long, sqlite3_column_double($0, 1)) }) }
}
