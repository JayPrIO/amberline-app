import Foundation

/// Calendars and rates that are not about one company.
public enum Economy {
    public struct Event: Codable, Sendable, Identifiable { public var id: String { "\(t)\(place)\(title)" }; public var t: Double, place, title: String, weight: Int, expected, before: String }
    public struct Curve: Sendable { public var day: String, points: [(years: Double, label: String, rate: Double)] }
    public struct Report: Sendable, Identifiable { public var id: String { ticker + day }; public var day, ticker, name, when, expected: String, cap: Double }
    public struct Listing: Sendable, Identifiable { public var id: String { name + date }; public var date, ticker, name, price, size: String }

    /// This week's economic releases, from Forex Factory's public file.
    /// It refuses frequent readers, so the last copy is kept on disk and used for three hours, or longer while the source is busy.
    public static func week() async throws -> [Event] {
        let file = "economy.json", kept = Paths.load([Event].self, file) ?? [], now = Date().timeIntervalSince1970
        let current = (kept.last?.t ?? 0) > now - 86400
        if current, Paths.age(file) < 3 * 3600 { return kept }
        do {
            let fresh = try await download()
            Paths.save(fresh, file)
            return fresh
        } catch {
            if current { return kept }
            throw FeedError("The calendar's source is busy. Trying again soon.")
        }
    }
    static func download() async throws -> [Event] {
        let f = ISO8601DateFormatter(), weights = ["High": 3, "Medium": 2, "Low": 1, "Holiday": 0]
        let events = try await Net.json("https://nfs.faireconomy.media/ff_calendar_thisweek.json").array.compactMap { x -> Event? in
            guard let d = x["date"].string.flatMap(f.date(from:)), let title = x["title"].string, let w = x["impact"].string.flatMap({ weights[$0] }) else { return nil }
            return Event(t: d.timeIntervalSince1970, place: x["country"].string ?? "", title: title, weight: w, expected: x["forecast"].string ?? "", before: x["previous"].string ?? "")
        }
        guard !events.isEmpty else { throw FeedError("The calendar is empty") }
        return events.sorted { $0.t < $1.t }
    }

    static let maturities: [(String, Double, String)] = [("BC_1MONTH", 1.0 / 12, "1M"), ("BC_3MONTH", 0.25, "3M"), ("BC_6MONTH", 0.5, "6M"), ("BC_1YEAR", 1, "1Y"), ("BC_2YEAR", 2, "2Y"), ("BC_3YEAR", 3, "3Y"), ("BC_5YEAR", 5, "5Y"), ("BC_7YEAR", 7, "7Y"), ("BC_10YEAR", 10, "10Y"), ("BC_20YEAR", 20, "20Y"), ("BC_30YEAR", 30, "30Y")]

    /// Daily curves in the US Treasury's file, oldest first.
    static func curves(_ xml: String) -> [Curve] {
        xml.components(separatedBy: "<entry>").dropFirst().compactMap { e in
            func value(_ k: String) -> String? { e.firstMatch(of: try! Regex("<d:\(k)[^>]*>([^<]+)<")).flatMap { $0.output[1].substring.map(String.init) } }
            guard let day = value("NEW_DATE").map({ String($0.prefix(10)) }) else { return nil }
            let p = maturities.compactMap { m in value(m.0).flatMap(Double.init).map { (years: m.1, label: m.2, rate: $0) } }
            return p.count > 4 ? Curve(day: day, points: p) : nil
        }.sorted { $0.day < $1.day }
    }

    /// The newest US Treasury yield curve, and the ones about a month and a year before.
    public static func yields() async throws -> (now: Curve, month: Curve?, year: Curve?) {
        let today = Day.newYork().day, y = Int(today.prefix(4))!, m = Int(today.dropFirst(5).prefix(2))!
        @Sendable func load(_ back: Int) async -> [Curve] {
            let k = y * 12 + m - 1 - back, month = String(format: "%04d%02d", k / 12, k % 12 + 1)
            let d = try? await Net.data(Net.url("https://home.treasury.gov/resource-center/data-chart-center/interest-rates/pages/xml", ["data": "daily_treasury_yield_curve", "field_tdr_date_value_month": month]))
            return d.map { curves(String(decoding: $0, as: UTF8.self)) } ?? []
        }
        async let a = load(0), b = load(1), c = load(12); let (now, before, year) = await (a, b, c)
        guard let last = now.last ?? before.last else { throw FeedError("The Treasury did not answer") }
        return (last, before.last { $0.day < last.day && Day.time(last.day) - Day.time($0.day) >= 25 * 86400 } ?? before.first, year.last)
    }

    /// Companies reporting results over the next days, biggest first within each day. From Nasdaq's public calendar.
    public static func reports(days: Int = 5) async throws -> [Report] {
        let start = Day.newYorkMidnight(), names = ["time-pre-market": "before open", "time-after-hours": "after close"]
        let dates = (0..<(days + 4)).map { Day.newYork(Date(timeIntervalSince1970: start + Double($0) * 86400 + 43200)) }.filter(\.weekday).prefix(days).map(\.day)
        let got = await Net.each(Array(dates), width: 3) { day -> [Report] in
            let rows = try await Net.json("https://api.nasdaq.com/api/calendar/earnings", ["date": day], headers: ["Accept": "application/json"])["data"]["rows"].array
            return rows.compactMap { x in
                guard let s = x["symbol"].string else { return nil }
                return Report(day: day, ticker: s.replacingOccurrences(of: ".", with: "-"), name: x["name"].string ?? "", when: names[x["time"].string ?? ""] ?? "", expected: x["epsForecast"].string ?? "", cap: Double((x["marketCap"].string ?? "").filter(\.isNumber)) ?? 0)
            }
        }
        guard !got.isEmpty else { throw FeedError("The earnings calendar did not answer") }
        return got.flatMap { $0 }.sorted { ($0.day, -$0.cap, $0.ticker) < ($1.day, -$1.cap, $1.ticker) }
    }

    /// New listings: upcoming first, then the ones that just priced.
    public static func listings() async throws -> [Listing] {
        let month = String(Day.newYork().day.prefix(7)), d = try await Net.json("https://api.nasdaq.com/api/ipo/calendar", ["date": month], headers: ["Accept": "application/json"])["data"]
        func read(_ rows: [JSON], _ key: String) -> [Listing] {
            rows.compactMap { x in x["companyName"].string.map { Listing(date: x[key].string ?? "", ticker: x["proposedTickerSymbol"].string ?? "", name: $0, price: x["proposedSharePrice"].string ?? "", size: x["dollarValueOfSharesOffered"].string ?? "") } }
        }
        return read(d["upcoming"]["upcomingTable"]["rows"].array, "expectedPriceDate") + read(d["priced"]["rows"].array, "pricedDate")
    }
}

/// Live order book and trades for a coin, from Kraken.
public enum CoinBook {
    public struct Rung: Sendable {
        public var price, size: Double
        public init(price: Double, size: Double) { self.price = price; self.size = size }
    }
    public struct Trade: Sendable, Identifiable { public var id: String; public var t, price, size: Double, buy: Bool }

    /// "ETHUSD" and "DOGE-USD" as Kraken writes them.
    static func pair(_ ticker: String) -> String { let c = Markets.feed(ticker).replacingOccurrences(of: "-USD", with: ""); return (["BTC": "XBT", "DOGE": "XDG"][c] ?? c) + "USD" }
    private static func ask(_ path: String, _ ticker: String, _ count: Int) async throws -> JSON {
        guard Markets.asset(ticker) == .crypto else { throw FeedError("Only coins have a public order book") }
        let j = try await Net.json("https://api.kraken.com/0/public/\(path)", ["pair": pair(ticker), "count": "\(count)"])
        if j["error"][0].exists { throw FeedError("Kraken does not list \(ticker)") }
        return j["result"].dict.first { $0.key != "last" }?.value ?? JSON(nil)
    }
    public static func book(_ ticker: String) async throws -> (bids: [Rung], asks: [Rung]) {
        let j = try await ask("Depth", ticker, 100)
        func side(_ k: String) -> [Rung] { j[k].array.compactMap { r in r[0].double.flatMap { p in r[1].double.map { Rung(price: p, size: $0) } } } }
        return (side("bids"), side("asks"))
    }
    public static func trades(_ ticker: String) async throws -> [Trade] {
        try await ask("Trades", ticker, 100).array.compactMap { r in
            guard let p = r[0].double, let q = r[1].double, let t = r[2].double else { return nil }
            return Trade(id: r[6].string ?? "\(t)\(p)\(q)", t: t, price: p, size: q, buy: r[3].string == "b")
        }.reversed()
    }
}
