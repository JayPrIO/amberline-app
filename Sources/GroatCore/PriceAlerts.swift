import Foundation

/// Tells you when a price reaches a level you chose. Plain arithmetic on the prices the app already fetches: no AI, no server.
public struct PriceAlert: Codable, Identifiable, Equatable, Sendable {
    public enum Test: String, Codable, CaseIterable, Sendable {
        case above, below, upToday, downToday

        public var words: String {
            switch self {
            case .above: "rises to"
            case .below: "falls to"
            case .upToday: "is up today by"
            case .downToday: "is down today by"
            }
        }
        /// Whether the level is a percentage and not a price.
        public var isPercent: Bool { self == .upToday || self == .downToday }
    }

    public var id = UUID(), ticker: String, test: Test, level: Double, note = "", repeats = false
    public var made = Date().timeIntervalSince1970, fired: Double?, armed = true

    public init(_ ticker: String, _ test: Test, _ level: Double, note: String = "", repeats: Bool = false) {
        self.ticker = ticker; self.test = test; self.level = level; self.note = note; self.repeats = repeats
    }

    /// Picks "rises to" or "falls to" from where the price is now.
    public init(_ ticker: String, level: Double, now: Double, note: String = "", repeats: Bool = false) {
        self.init(ticker, level >= now ? .above : .below, level, note: note, repeats: repeats)
    }

    public var levelText: String {
        if test.isPercent { return Fmt.num(level, 1) + "%" }
        return level >= 10 && level == level.rounded() ? Fmt.num(level, 0) : Fmt.price(level)
    }
    /// "rises to 150.00", "is down 5.0% today".
    public var phrase: String {
        switch test {
        case .above, .below: "\(test.words) \(levelText)"
        case .upToday: "is up \(levelText) today"
        case .downToday: "is down \(levelText) today"
        }
    }
    public var title: String { "\(ticker) \(phrase)" }

    public func isMet(_ q: Quote) -> Bool {
        switch test {
        case .above: q.last >= level
        case .below: q.last <= level
        case .upToday: q.pct >= level
        case .downToday: q.pct <= -level
        }
    }

    /// How far the price still has to go, as a share of the price. Nil for daily moves.
    public func distance(_ q: Quote) -> Double? { test.isPercent || q.last <= 0 ? nil : level / q.last - 1 }

    /// Clear of the level by enough that touching it again is news: half a percent, or half a point for daily moves.
    func isClear(_ q: Quote) -> Bool {
        switch test {
        case .above: q.last < level * 0.995
        case .below: q.last > level * 1.005
        case .upToday: q.pct < level - 0.5
        case .downToday: q.pct > -level + 0.5
        }
    }
}

public enum PriceAlerts {
    /// Prices older than this say nothing about now. Weekend stock prices are older, so they cannot set anything off.
    static let freshest = 20.0 * 60

    /// Checks every alert against the latest prices. Returns the updated list and the ones that just went off.
    /// One-time alerts go off once. Repeating ones go quiet until the price has moved clear of the level.
    public static func check(_ alerts: [PriceAlert], _ quotes: [String: Quote], now: Double = Date().timeIntervalSince1970) -> (alerts: [PriceAlert], fired: [(PriceAlert, Quote)]) {
        var all = alerts, fired: [(PriceAlert, Quote)] = []
        for i in all.indices {
            guard let q = quotes[all[i].ticker], q.last > 0, now - q.ts < freshest + Double(q.delay) * 60 else { continue }
            if all[i].armed {
                guard all[i].isMet(q) else { continue }
                all[i].armed = false; all[i].fired = now; fired.append((all[i], q))
            } else if all[i].repeats, all[i].isClear(q) {
                all[i].armed = true
            }
        }
        return (all, fired)
    }

    public static func message(_ a: PriceAlert, _ q: Quote) -> String {
        let move = "\(a.ticker) is at \(Fmt.price(q.last)), \(Fmt.pct(q.pct / 100, 2)) today"
        return "\(move). You asked to know when it \(a.phrase)." + (a.note.isEmpty ? "" : " Note: \(a.note)")
    }

    /// "NVDA 130", "NVDA > 130", "NVDA +5%", "NVDA -5%". Nil when it is not an alert.
    public static func parse(_ level: String, ticker: String, now: Double?) -> PriceAlert? {
        var s = level.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "$", with: "").trimmingCharacters(in: .whitespaces)
        if s.hasSuffix("%") {
            guard let v = Double(s.dropLast()), v != 0, abs(v) <= 100 else { return nil }
            return PriceAlert(ticker, v > 0 ? .upToday : .downToday, abs(v))
        }
        var forced: PriceAlert.Test?
        if let c = s.first, c == ">" || c == "<" { forced = c == ">" ? .above : .below; s = String(s.dropFirst()).trimmingCharacters(in: .whitespaces) }
        guard let v = Double(s), v > 0, v.isFinite, v < 1e12 else { return nil }
        if let forced { return PriceAlert(ticker, forced, v) }
        return now.map { PriceAlert(ticker, level: v, now: $0) }
    }
}
