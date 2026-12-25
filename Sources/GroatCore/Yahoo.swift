import Foundation

public struct Quote: Codable, Sendable, Equatable {
    public var symbol: String, name: String, last, chg, pct, ts: Double, delay: Int, source: String
    public var cap, pe, d50, d200, high52, volume, avgVolume: Double?
    public var open, high, low, low52, bid, ask, before, later, laterPct: Double?, early: Bool?      // `later` is the price outside market hours, `early` when that is before the open
    public var kind, currency: String?
    public init(symbol: String, name: String = "", last: Double, chg: Double, pct: Double, ts: Double, delay: Int = 0, source: String) { self.symbol = symbol; self.name = name; self.last = last; self.chg = chg; self.pct = pct; self.ts = ts; self.delay = delay; self.source = source }
}

/// Yahoo Finance's public feeds. Unofficial and for personal use; each user fetches directly from their own Mac.
public actor Yahoo {
    public static let shared = Yahoo()
    private var crumb: String?, ses: URLSession = Yahoo.fresh(), signing: Task<String, Error>?
    static func fresh() -> URLSession { let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 20; c.httpMaximumConnectionsPerHost = 8; c.httpCookieAcceptPolicy = .always; return URLSession(configuration: c) }

    private func token() async throws -> String {
        if let crumb { return crumb }; if let signing { return try await signing.value }
        let s = ses, t = Task { () throws -> String in
            var r = URLRequest(url: URL(string: "https://fc.yahoo.com/")!); r.setValue(Net.agent, forHTTPHeaderField: "User-Agent"); _ = try? await s.data(for: r)      // sets the cookie; the page itself is a 404
            for h in ["query1", "query2"] { if let d = try? await Net.data(URL(string: "https://\(h).finance.yahoo.com/v1/test/getcrumb")!, session: s), let c = String(data: d, encoding: .utf8), !c.isEmpty, c.count < 40, !c.contains("<") { return c } }
            throw FeedError("Yahoo did not accept the connection") }
        signing = t; defer { signing = nil }; let c = try await t.value; crumb = c; return c }
    func signed(_ u: String, _ q: [String: String]) async throws -> JSON {
        for k in 0..<2 { var q = q; q["crumb"] = try await token()
            do { return try JSON(data: await Net.data(Net.url(u, q), session: ses)) } catch { if k == 1 { throw error }; crumb = nil; ses = Self.fresh() } }
        throw FeedError("Yahoo is unavailable") }

    /// Batch quotes. The change comes from the quote itself, because Yahoo's daily candles can miss a session.
    public func quotes(_ s: [String], retry: Bool = true) async throws -> [String: Quote] {
        var out: [String: Quote] = [:]; var i = 0
        while i < s.count {
            let part = Array(s[i..<min(i + 200, s.count)]); i += 200
            for q in try await signed("https://query1.finance.yahoo.com/v7/finance/quote", ["symbols": part.joined(separator: ",")])["quoteResponse"]["result"].array {
                guard let k = q["symbol"].string, let p = q["regularMarketPrice"].double, let c = q["regularMarketChange"].double, let r = q["regularMarketChangePercent"].double, let t = q["regularMarketTime"].double else { continue }
                var x = Quote(symbol: k, name: q["shortName"].string ?? k, last: p, chg: c, pct: r, ts: t, delay: q["exchangeDataDelayedBy"].int ?? 0, source: "Yahoo")
                x.cap = q["marketCap"].double; x.pe = q["trailingPE"].double; x.d50 = q["fiftyDayAverage"].double; x.d200 = q["twoHundredDayAverage"].double; x.high52 = q["fiftyTwoWeekHigh"].double; x.volume = q["regularMarketVolume"].double; x.avgVolume = q["averageDailyVolume3Month"].double
                x.open = q["regularMarketOpen"].double; x.high = q["regularMarketDayHigh"].double; x.low = q["regularMarketDayLow"].double; x.low52 = q["fiftyTwoWeekLow"].double; x.before = q["regularMarketPreviousClose"].double
                x.bid = q["bid"].double.flatMap { $0 > 0 ? $0 : nil }; x.ask = q["ask"].double.flatMap { $0 > 0 ? $0 : nil }; x.kind = q["quoteType"].string; x.currency = q["currency"].string
                if let state = q["marketState"].string, state != "REGULAR" { let k = state == "PRE" ? "pre" : "post"; x.early = state == "PRE"; x.later = q[k + "MarketPrice"].double; x.laterPct = q[k + "MarketChangePercent"].double }
                out[k] = x } }
        let miss = s.filter { out[$0] == nil }; if retry, !miss.isEmpty, let m = try? await quotes(miss, retry: false) { out.merge(m) { a, _ in a } }
        return out }

    public struct Chart: Sendable { public var candles: [Candle], splits: [(t: Int, ratio: Double)], currency: String, tz: Int, name: String, official: (t: Int, price: Double)? }
    public nonisolated func chart(_ s: String, range: String? = nil, from: Int? = nil, interval: String = "1d", adjusted: Bool = true) async throws -> Chart {
        var q = ["interval": interval, "events": "div,splits", "includePrePost": "false"]; if let from { q["period1"] = "\(from)"; q["period2"] = "\(Int(Date().timeIntervalSince1970) + 86400)" } else { q["range"] = range ?? "1y" }
        guard let e = s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { throw FeedError("Unknown symbol") }
        let r = try await Net.json("https://query1.finance.yahoo.com/v8/finance/chart/\(e)", q)["chart"]["result"][0], ts = r["timestamp"].array, x = r["indicators"]["quote"][0], adj = r["indicators"]["adjclose"][0]["adjclose"].array
        let (o, h, l, c, v) = (x["open"].array, x["high"].array, x["low"].array, x["close"].array, x["volume"].array), tz = r["meta"]["gmtoffset"].int ?? 0; var out: [Candle] = []
        for i in ts.indices { guard i < c.count, let t = ts[i].int, let C = c[i].double, let O = o[i].double, let H = h[i].double, let L = l[i].double else { continue }
            let k = adjusted && i < adj.count ? (adj[i].double ?? C) / C : 1, day = interval == "1d" ? (t + tz) / 86400 * 86400 : t      // daily bars are stamped with their exchange-local date
            let b = Candle(t: day, o: O * k, h: H * k, l: L * k, c: C * k, v: v[i].double ?? 0); guard b.sane else { continue }; if out.last?.t == day { out[out.count - 1] = b } else { out.append(b) } }
        guard !out.isEmpty else { throw FeedError("No prices found for \(s)") }
        return Chart(candles: out, splits: r["events"]["splits"].dict.values.compactMap { a in guard let t = a["date"].int, let n = a["numerator"].double, let d = a["denominator"].double, d > 0 else { return nil }; return (t, n / d) }.sorted { $0.t < $1.t }, currency: r["meta"]["currency"].string ?? "USD", tz: tz, name: r["meta"]["shortName"].string ?? s, official: r["meta"]["regularMarketTime"].int.flatMap { t in r["meta"]["regularMarketPrice"].double.map { (t, $0) } }) }

    /// Daily candles with any session Yahoo dropped in the last month rebuilt from hourly bars. Returns the rebuilt days too.
    public nonisolated func daily(_ s: String, from: Int, adjusted: Bool = true, repair: Bool = true) async throws -> (candles: [Candle], rebuilt: [Int], splits: [(t: Int, ratio: Double)]) {
        let d = try await chart(s, from: from, adjusted: adjusted)
        guard repair else { return (d.candles, [], d.splits) }
        let r = await repaired(d, s)
        return (r.candles, r.rebuilt, d.splits)
    }
    /// A daily chart with recent missing sessions filled in.
    nonisolated func repaired(_ d: Chart, _ s: String) async -> (candles: [Candle], rebuilt: [Int]) {
        guard let h = try? await chart(s, range: "1mo", interval: "1h") else { return (d.candles, []) }
        let add = Self.rebuild(missingFrom: d.candles, hourly: h.candles, tz: h.tz, official: h.official)
        return ((d.candles + add).sorted { $0.t < $1.t }, add.map(\.t))
    }
    /// Daily candles for the days that `daily` lacks, made from hourly ones.
    /// Yahoo adds an extra bar that starts at the closing bell and can hold after-hours trades, so bars out of step with the first are ignored.
    /// `official` is the latest regular price and its time. It is the true close of the latest day.
    public static func rebuild(missingFrom daily: [Candle], hourly: [Candle], tz: Int, official: (t: Int, price: Double)?) -> [Candle] {
        guard let first = daily.first?.t else { return [] }
        let have = Set(daily.map(\.t))
        func day(_ t: Int) -> Int { (t + tz) / 86400 * 86400 }
        return Dictionary(grouping: hourly) { day($0.t) }.filter { $0.key > first && !have.contains($0.key) }.map { t, all in
            let bars = all.filter { ($0.t - all[0].t) % 3600 == 0 }
            var c = Candle(t: t, o: bars[0].o, h: bars.map(\.h).max()!, l: bars.map(\.l).min()!, c: bars.last!.c, v: bars.reduce(0) { $0 + $1.v })
            if let official, day(official.t) == t, official.price > 0 { c.c = official.price; c.h = max(c.h, c.c); c.l = min(c.l, c.c) }
            return c
        }.sorted { $0.t < $1.t }
    }

    static let items = ["revenue": "TotalRevenue", "gross": "GrossProfit", "operating": "OperatingIncome", "net": "NetIncome", "eps": "DilutedEPS", "shares": "DilutedAverageShares", "ocf": "OperatingCashFlow", "capex": "CapitalExpenditure", "equity": "StockholdersEquity", "assets": "TotalAssets", "cash": "CashAndCashEquivalents", "debt": "TotalDebt"]
    public nonisolated func annual(_ s: String) async throws -> [Year] {
        let codes = ["EQ2CG_12M": "revenue", "EQ4P8_12M": "eps", "EQAFC_12M": "shares"]                  // Yahoo's newer names for rows it now leaves empty
        let types = (Self.items.values.map { "annual" + $0 } + codes.keys).joined(separator: ","), now = Int(Date().timeIntervalSince1970); var by: [String: Year] = [:]
        for r in try await Net.json("https://query2.finance.yahoo.com/ws/fundamentals-timeseries/v1/finance/timeseries/\(s)", ["type": types, "period1": "\(now - 6 * 365 * 86400)", "period2": "\(now)"])["timeseries"]["result"].array {
            guard let ty = r["meta"]["type"][0].string, let k = codes[ty] ?? Self.items.first(where: { "annual" + $0.value == ty })?.key else { continue }
            for x in r[ty].array { if let d = x["asOfDate"].string, let v = x["reportedValue"]["raw"].double ?? x["restatedValue"]["raw"].double { by[d, default: Year(end: d)].v[k] = k == "capex" ? abs(v) : v; if let c = x["currencyCode"].string { by[d]!.currency = c } } } }
        let years = by.values.filter { $0.v["revenue"] != nil && $0.v["net"] != nil }.sorted { $0.end < $1.end }
        return years.filter { $0.currency == years.last?.currency }.map { var y = $0; y.filed = Day.add(y.end, 60); return y } }      // a company that switched currency starts afresh
    public struct Profile: Sendable { public var summary: String, forwardPE, target, beta, short, growth0, growth1: Double?, analysts: Int? }
    public func profile(_ s: String) async throws -> Profile {
        let r = try await signed("https://query2.finance.yahoo.com/v10/finance/quoteSummary/\(s)", ["modules": "assetProfile,summaryDetail,financialData,defaultKeyStatistics,earningsTrend"])["quoteSummary"]["result"][0], g = { (p: String) in r["earningsTrend"]["trend"].array.first { $0["period"].string == p }?["revenueEstimate"]["growth"]["raw"].double }
        return Profile(summary: r["assetProfile"]["longBusinessSummary"].string ?? "", forwardPE: r["summaryDetail"]["forwardPE"]["raw"].double, target: r["financialData"]["targetMeanPrice"]["raw"].double, beta: r["summaryDetail"]["beta"]["raw"].double, short: r["defaultKeyStatistics"]["shortPercentOfFloat"]["raw"].double, growth0: g("0y"), growth1: g("+1y"), analysts: r["financialData"]["numberOfAnalystOpinions"]["raw"].int) }
    public nonisolated func headlines(_ s: String, _ n: Int = 6) async throws -> [Story] {
        try await Net.json("https://query1.finance.yahoo.com/v1/finance/search", ["q": s, "newsCount": "\(n)", "quotesCount": "0"])["news"].array.compactMap { x in guard let t = x["title"].string, let l = x["link"].string, l.hasPrefix("https://"), let d = x["providerPublishTime"].double else { return nil }; return Story(ts: d, source: x["publisher"].string ?? "Yahoo Finance", title: News.clean(t), link: l, tags: News.tags(t)) } }
}

public enum Day {
    static let f: DateFormatter = { let f = DateFormatter(); f.calendar = Trend.utc; f.timeZone = TimeZone(identifier: "UTC"); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f }()
    public static func string(_ t: Int) -> String { f.string(from: Date(timeIntervalSince1970: Double(t))) }
    public static func time(_ s: String) -> Int { Int(f.date(from: s)?.timeIntervalSince1970 ?? 0) }
    public static func add(_ s: String, _ d: Int) -> String { string(time(s) + d * 86400) }
    public static func newYork(_ d: Date = Date()) -> (day: String, weekday: Bool, minute: Int) { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; let p = c.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: d); return (String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!), (2...6).contains(p.weekday!), p.hour! * 60 + p.minute!) }
    /// When today began in New York.
    public static func newYorkMidnight(_ d: Date = Date()) -> Double { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c.startOfDay(for: d).timeIntervalSince1970 }
    /// Drops today's stock candle until the New York close.
    public static func settled(_ d: [Candle], crypto: Bool) -> [Candle] { if crypto { let t = Int(Date().timeIntervalSince1970) / 86400 * 86400; return d.filter { $0.t < t } }; let n = newYork(); return n.minute >= 965 ? d : d.filter { $0.t < time(n.day) } }
}

/// One fiscal year. `filed` is when the numbers became public.
/// Amounts are in `currency`, the one the company reports in, which is often not the one its shares trade in.
public struct Year: Codable, Sendable { public var end: String, filed = "", v: [String: Double] = [:], link: String?, currency: String?
    public init(end: String) { self.end = end } }
