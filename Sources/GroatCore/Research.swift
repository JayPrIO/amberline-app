import Foundation

/// Company financials: SEC filings when a contact is set (the SEC requires one), otherwise Yahoo's last four years.
public enum Research {
    public struct Filing: Codable, Sendable { public var form, date: String, lines: [String], link: String }
    public struct Val: Codable, Sendable { public var t: Int, pe, evs: Double? }
    public struct Company: Codable, Sendable { public var symbol, name: String, made: Double, source: String, note: String?, years: [Year], filings: [Filing], candles: [Candle], valuation: [Val], moved: [String]
        /// What the accounts are in, and what the shares trade in. Saved files without them predate currencies and must be loaded again.
        public var currency, priceCurrency: String?
        public var price: Double { candles.last?.c ?? 0 }; public var drop: Double { (candles.last?.c ?? 0) / (candles.map(\.c).max() ?? 1) - 1 } }
    static let tags: [(String, [String])] = [("revenue", ["RevenueFromContractWithCustomerExcludingAssessedTax", "Revenues", "SalesRevenueNet", "RevenueFromContractWithCustomerIncludingAssessedTax"]), ("gross", ["GrossProfit"]), ("cogs", ["CostOfRevenue", "CostOfGoodsAndServicesSold", "CostOfGoodsSold"]), ("operating", ["OperatingIncomeLoss"]), ("net", ["NetIncomeLoss", "ProfitLoss"]), ("eps", ["EarningsPerShareDiluted"]), ("shares", ["WeightedAverageNumberOfDilutedSharesOutstanding"]), ("ocf", ["NetCashProvidedByUsedInOperatingActivities", "NetCashProvidedByUsedInOperatingActivitiesContinuingOperations"]), ("capex", ["PaymentsToAcquirePropertyPlantAndEquipment", "PaymentsToAcquireProductiveAssets"]), ("equity", ["StockholdersEquity"]), ("assets", ["Assets"]), ("cash", ["CashAndCashEquivalentsAtCarryingValue"]), ("debt", ["LongTermDebt", "LongTermDebtNoncurrent"])]

    /// Annual figures from 10-K facts. Per-share items are put on today's share basis, because filings before a split are not.
    public static func annual(_ facts: JSON, splits: [(t: Int, ratio: Double)], cik: Int) -> [Year] {
        var Y: [String: Year] = [:], src: [String: (tag: String, accn: String)] = [:]
        for (item, list) in tags { for tag in list { let units = facts["us-gaap"][tag]["units"].dict      // dollars when there are any, so currencies never mix
            if let unit = ["USD", "USD/shares", "shares"].first(where: { units[$0] != nil }) ?? units.keys.sorted().first, let v = units[unit] {
            for e in v.array.sorted(by: { ($0["filed"].string ?? "") < ($1["filed"].string ?? "") }) {
                guard let form = e["form"].string, form.hasPrefix("10-K"), let end = e["end"].string, let val = e["val"].double, let filed = e["filed"].string, let accn = e["accn"].string else { continue }
                if let s = e["start"].string { let d = (Day.time(end) - Day.time(s)) / 86400; if !(340...380).contains(d) { continue } }
                let k = end + item; if let o = src[k], o.tag != tag { continue }; var x = val
                if item == "eps" || item == "shares" { let f = splits.filter { $0.t > Day.time(filed) }.reduce(1) { $0 * $1.ratio }; x = item == "eps" ? x / f : x * f }
                var y = Y[end] ?? Year(end: end); y.v[item] = x; if item == "revenue" { y.currency = unit }; y.filed = y.filed.isEmpty ? filed : min(y.filed, filed); Y[end] = y; src[k] = (tag, accn) } } } }
        return Array(Y.values.filter { $0.v["revenue"] != nil && $0.v["net"] != nil }.sorted { $0.end < $1.end }.map { y in var y = y
            if y.v["gross"] == nil, let c = y.v["cogs"] { y.v["gross"] = y.v["revenue"]! - c }; if let a = (src[y.end + "revenue"] ?? src[y.end + "net"])?.accn { y.link = "https://www.sec.gov/Archives/edgar/data/\(cik)/\(a.replacingOccurrences(of: "-", with: ""))/\(a)-index.htm" }; return y }.suffix(10)) }
    public static func ratios(_ ys: [Year]) -> [Year] { var out = ys
        for i in ys.indices { let y = ys[i].v, p = i > 0 ? ys[i - 1].v : [:]; func d(_ a: Double?, _ b: Double?) -> Double? { guard let a, let b, b != 0 else { return nil }; return a / b }; let r = y["revenue"]
            out[i].v["growth"] = d(r, p["revenue"]).map { $0 - 1 }; out[i].v["gross_m"] = d(y["gross"], r); out[i].v["op_m"] = d(y["operating"], r); if let a = y["ocf"], let b = y["capex"] { out[i].v["fcf"] = a - b }
            out[i].v["roe"] = d(y["net"], y["equity"].map { e in p["equity"].map { (e + $0) / 2 } ?? e }) }
        return out }

    static func sec(_ u: String, _ who: String) async throws -> JSON { try await Task.sleep(for: .milliseconds(150)); return try JSON(data: await Net.data(URL(string: u)!, headers: ["User-Agent": who], timeout: 40)) }
    static func cik(_ s: String, _ who: String) async throws -> Int { let f = "research/ciks.json"; var m = Paths.age(f) < 30 * 86400 ? Paths.load([String: Int].self, f) : nil
        if m == nil { m = Dictionary(try await sec("https://www.sec.gov/files/company_tickers.json", who).dict.values.compactMap { v in v["ticker"].string.flatMap { t in v["cik_str"].int.map { (t, $0) } } }) { a, _ in a }; Paths.save(m!, f) }
        guard let c = m![s] else { throw FeedError("\(s) does not file with the SEC") }; return c }
    static let items = ["1.01": "signed a material agreement", "1.05": "reported a cybersecurity incident", "2.01": "completed an acquisition or sale", "2.02": "published results", "2.03": "took on new debt", "3.02": "sold unregistered shares", "5.02": "changed directors or executives", "5.03": "amended its bylaws", "5.07": "reported shareholder votes", "7.01": "shared information with investors", "8.01": "announced other events", "9.01": "attached exhibits"]
    static func filings(_ c: Int, _ facts: JSON, _ who: String) async throws -> [Filing] { let r = try await sec(String(format: "https://data.sec.gov/submissions/CIK%010d.json", c), who)["filings"]["recent"], forms = r["form"].array.map { $0.string ?? "" }; var o: [Filing] = []
        for form in ["8-K", "10-Q"] { guard let i = forms.firstIndex(of: form), let a = r["accessionNumber"][i].string else { continue }; var L: [String] = []
            if form == "8-K" { L = (r["items"][i].string ?? "").split(separator: ",").prefix(3).map { "Item \($0): \(items[String($0)] ?? "see filing")" } } else {
                for (item, name) in [("revenue", "Revenue"), ("operating", "Operating income"), ("eps", "Diluted EPS")] { var q: [String: Double] = [:]
                    for t in tags.first(where: { $0.0 == item })!.1 { for (_, u) in facts["us-gaap"][t]["units"].dict { for e in u.array where e["accn"].string == a { if let s = e["start"].string, let n = e["end"].string, let v = e["val"].double, (80...100).contains((Day.time(n) - Day.time(s)) / 86400) { q[n] = v } } } }
                    let z = q.sorted { $0.key < $1.key }; if z.count >= 2, let x = z.last?.value, let y = z.first?.value, y != 0 { L.append("\(name) \(item == "eps" ? Fmt.num(x) : Fmt.money(x)) vs \(item == "eps" ? Fmt.num(y) : Fmt.money(y)) a year earlier (\(Fmt.pct(x / y - 1, 0)))") } } }
            o.append(Filing(form: form, date: r["filingDate"][i].string ?? "", lines: L, link: "https://www.sec.gov/Archives/edgar/data/\(c)/\(a.replacingOccurrences(of: "-", with: ""))/\(r["primaryDocument"][i].string ?? "")")) }
        return o }

    public static func company(_ s: String, contact: String?) async throws -> Company {
        let now = Int(Date().timeIntervalSince1970); var px = try await Yahoo.shared.chart(s, from: now - 5 * 365 * 86400, adjusted: false); px.candles = await Yahoo.shared.repaired(px, s).candles; var ys: [Year] = [], fl: [Filing] = [], src = "Yahoo, last 4 years", note: String?
        if let who = contact, who.contains("@") { do { let c = try await cik(s, who), f = try await sec(String(format: "https://data.sec.gov/api/xbrl/companyfacts/CIK%010d.json", c), who)["facts"], all = try await Yahoo.shared.chart(s, from: now - 15 * 365 * 86400).splits
            ys = annual(f, splits: all, cik: c); fl = (try? await filings(c, f, who)) ?? []; src = "SEC filings" } catch { note = "SEC data was not available (\(error.localizedDescription)), so this is Yahoo's." } }
        if ys.isEmpty { ys = try await Yahoo.shared.annual(s); src = "Yahoo, last 4 years" }; ys = ratios(ys); var val: [Val] = []
        let books = ys.last?.currency ?? "USD", (traded, unit) = major(px.currency); var rates: [Candle] = []      // accounts in one currency, shares in another
        if books != traded { rates = (try? await Yahoo.shared.chart("\(books)\(traded)=X", from: now - 5 * 365 * 86400 - 30 * 86400).candles) ?? []; if rates.isEmpty { note = [note, "There is no \(books) to \(traded) exchange rate, so P/E and EV/sales are left out."].compactMap { $0 }.joined(separator: " ") } }
        for (i, b) in px.candles.enumerated() where i % 5 == 4 || i == px.candles.count - 1 { let d = Day.string(b.t); guard let y = ys.last(where: { $0.filed <= d })?.v, let sh = y["shares"], let r = y["revenue"], r > 0, let fx = books == traded ? 1 : rates.last(where: { $0.t <= b.t })?.c else { continue }; let p = b.c * unit      // only figures already public that week
            val.append(Val(t: b.t, pe: (y["eps"] ?? 0) > 0 ? p / (y["eps"]! * fx) : nil, evs: (p * sh + ((y["debt"] ?? 0) - (y["cash"] ?? 0)) * fx) / (r * fx))) }
        var o = Company(symbol: s, name: px.name, made: Double(now), source: src, note: note, years: ys, filings: fl, candles: px.candles, valuation: val, moved: [], currency: books, priceCurrency: px.currency); if let old = Paths.load(Company.self, "research/\(s).json"), old.currency != nil { o.moved = moved(old, o) }; Paths.save(o, "research/\(s).json"); return o }
    /// Some exchanges quote in hundredths: London in pence, Johannesburg in cents, Tel Aviv in agorot.
    public static func major(_ c: String) -> (String, Double) { ["GBp": ("GBP", 0.01), "GBX": ("GBP", 0.01), "ZAc": ("ZAR", 0.01), "ILA": ("ILS", 0.01)][c] ?? (c, 1) }
    static func moved(_ a: Company, _ b: Company) -> [String] { var o: [String] = []; func add(_ n: String, _ x: Double?, _ y: Double?) { if let x, let y, x != 0, abs(y / x - 1) > 0.1 { o.append("\(n) \(Fmt.pct(y / x - 1, 0))") } }
        add("Price", a.price, b.price); add("P/E", a.valuation.last?.pe, b.valuation.last?.pe); add("EV/sales", a.valuation.last?.evs, b.valuation.last?.evs); return o }
}

public enum Screener {
    public struct Row: Codable, Sendable, Identifiable { public var id: String { s }; public var s, name, sector: String, sp: Bool, price, chg: Double, cap, pe, d50, d200, high, rv, rsi: Double?
        public init(s: String, name: String, sector: String, sp: Bool, price: Double, chg: Double, cap: Double?, pe: Double?, d50: Double?, d200: Double?, high: Double?, rv: Double?, rsi: Double?) { self.s = s; self.name = name; self.sector = sector; self.sp = sp; self.price = price; self.chg = chg; self.cap = cap; self.pe = pe; self.d50 = d50; self.d200 = d200; self.high = high; self.rv = rv; self.rsi = rsi } }
    public struct Filter: Codable, Sendable, Equatable { public var sector = "", spOnly = false, min: [String: Double] = [:], max: [String: Double] = [:]; public init() {} }
    public struct Saved: Codable, Sendable, Identifiable { public var id: String { name }; public var name: String, filter: Filter, members: [String]; public init(name: String, filter: Filter, members: [String]) { self.name = name; self.filter = filter; self.members = members } }
    /// key, label, multiplier from what people type to what is stored
    public static let fields: [(key: String, label: String, k: Double)] = [("cap", "Market cap, $B", 1e9), ("pe", "P/E", 1), ("chg", "Change today, %", 0.01), ("d50", "Above 50-day avg, %", 0.01), ("d200", "Above 200-day avg, %", 0.01), ("high", "From 52w high, %", 0.01), ("rsi", "RSI 14", 1), ("rv", "Relative volume", 1)]
    static func value(_ r: Row, _ k: String) -> Double? { switch k { case "cap": r.cap; case "pe": r.pe; case "chg": r.chg; case "d50": r.d50; case "d200": r.d200; case "high": r.high; case "rsi": r.rsi; default: r.rv } }
    public static func apply(_ f: Filter, _ rows: [Row]) -> [Row] { rows.filter { r in (f.sector.isEmpty || r.sector == f.sector) && (!f.spOnly || r.sp) && fields.allSatisfy { x in let v = value(r, x.key); if let m = f.min[x.key] { guard let v, v >= m * x.k else { return false } }; if let m = f.max[x.key] { guard let v, v <= m * x.k else { return false } }; return true } } }
    static func csv(_ n: String) -> [[String]] { guard let t = try? String(contentsOf: Paths.resources.appendingPathComponent(n), encoding: .utf8) else { return [] }
        return t.split(whereSeparator: \.isNewline).dropFirst().map { l in var o: [String] = [], c = "", q = false; for ch in l { if ch == "\"" { q.toggle() } else if ch == ",", !q { o.append(c); c = "" } else { c.append(ch) } }; o.append(c); return o } }
    public static let universe: [(s: String, name: String, sector: String)] = csv("universe.csv").compactMap { $0.count > 2 ? ($0[0], $0[1], $0[2]) : nil }
    public static let sp500: [(s: String, name: String, sector: String)] = csv("sp500.csv").compactMap { $0.count > 2 ? ($0[0], $0[1], $0[2]) : nil }
    public static func rows(rsi: [String: Double]) async throws -> [Row] { let sp = Set(sp500.map(\.s)), q = try await Yahoo.shared.quotes(universe.map(\.s), retry: false), now = Date().timeIntervalSince1970
        return universe.compactMap { u in guard let a = q[u.s], now - a.ts < 7 * 86400 else { return nil }; func rel(_ x: Double?) -> Double? { x.flatMap { $0 > 0 ? a.last / $0 - 1 : nil } }
            return Row(s: u.s, name: u.name, sector: u.sector, sp: sp.contains(u.s), price: a.last, chg: a.pct / 100, cap: a.cap, pe: a.pe, d50: rel(a.d50), d200: rel(a.d200), high: rel(a.high52), rv: a.volume.flatMap { v in a.avgVolume.flatMap { $0 > 0 ? v / $0 : nil } }, rsi: rsi[u.s]) } }
}

/// Daily S&P 500 ranking with the trained model.
public enum Ranking {
    public struct Pick: Codable, Sendable, Identifiable { public var id: String { symbol }; public var symbol, name: String, long: Bool, rank: Int, close, score: Double, why: [String] }
    public struct Listing: Codable, Sendable { public var made: Double, day: Int, picks: [Pick] }
    public struct Scored: Codable, Sendable, Identifiable { public var id: Int { day }; public var day, scored: Int, long, short, market: Double, right: Int }
    public struct Output: Codable, Sendable { public var listing: Listing, history: [Scored], rsi: [String: Double] }
    public static func run(progress: @escaping @Sendable (Int) -> Void = { _ in }) async throws -> Output {
        guard let m = TreeModel(text: try String(contentsOf: Paths.resources.appendingPathComponent("scanner-model.txt"), encoding: .utf8)) else { throw FeedError("The scanner's model file is damaged") }
        let U = Screener.sp500, from = Int(Date().timeIntervalSince1970) - 260 * 86400, spy = try await Yahoo.shared.daily("SPY", from: from), repair = !spy.rebuilt.isEmpty; let done = Counter()
        let got = await Net.each(U.map(\.s), width: 10) { s in let d = try await Yahoo.shared.daily(s, from: from, repair: repair).candles; progress(await done.up()); return (s, Day.settled(d, crypto: false)) }
        guard let day = got.compactMap({ $0.1.last?.t }).max(), got.count > U.count * 8 / 10 else { throw FeedError("Too few prices arrived; try again in a few minutes") }
        let px = Dictionary(got) { $1 }, X = got.filter { $0.1.last?.t == day && $0.1.count > 61 }.map { ($0.0, Alpha158.last($0.1)) }, S = X.map { ($0.0, $0.1, m.predict($0.1)) }.sorted { $0.2 > $1.2 }; let names = Dictionary(uniqueKeysWithValues: U.map { ($0.s, $0.name) })
        let med = (0..<m.names.count).map { j in median(X.map { $0.1[j] }.filter(\.isFinite)) }
        func pick(_ a: (String, [Double], Double), _ long: Bool, _ r: Int) -> Pick { let c = m.contributions(a.1); var why: [String] = [], seen = Set<String>()
            for j in c.indices.sorted(by: { long ? c[$0] > c[$1] : c[$0] < c[$1] }) { let w = Alpha158.words(m.names[j]); if seen.insert(w).inserted { why.append("\(w) (\(a.1[j] > med[j] ? "high" : "low"))") }; if why.count == 3 { break } }
            return Pick(symbol: a.0, name: names[a.0] ?? a.0, long: long, rank: r, close: px[a.0]!.last!.c, score: a.2, why: why) }
        let L = Listing(made: Date().timeIntervalSince1970, day: day, picks: S.prefix(10).enumerated().map { pick($1, true, $0 + 1) } + S.suffix(10).reversed().enumerated().map { pick($1, false, $0 + 1) })
        var all = (Paths.load([Listing].self, "scanner-lists.json") ?? []).filter { $0.day != day }; all.append(L); Paths.save(Array(all.suffix(400)), "scanner-lists.json")
        let o = Output(listing: L, history: all.compactMap { score($0, px) }, rsi: px.compactMapValues { d in d.count > 60 ? TA.rsi(d.map(\.c), 14).last : nil }); Paths.save(o, "scanner.json"); return o }
    /// What a past list did: bought at the close it was made on, sold at the next close.
    static func score(_ l: Listing, _ px: [String: [Candle]]) -> Scored? { var next: Int?; let r: [String: Double] = px.compactMapValues { d in guard let i = d.firstIndex(where: { $0.t == l.day }), i + 1 < d.count else { return nil }; next = d[i + 1].t; return d[i + 1].c / d[i].c - 1 }
        guard let next, !r.isEmpty else { return nil }; let m = r.values.reduce(0, +) / Double(r.count); func avg(_ long: Bool) -> Double { let x = l.picks.filter { $0.long == long }.compactMap { r[$0.symbol] }; return x.isEmpty ? 0 : x.reduce(0, +) / Double(x.count) }
        return Scored(day: l.day, scored: next, long: avg(true), short: avg(false), market: m, right: l.picks.filter { p in r[p.symbol].map { p.long ? $0 > m : $0 < m } ?? false }.count) }
}
actor Counter { var n = 0; func up() -> Int { n += 1; return n } }
