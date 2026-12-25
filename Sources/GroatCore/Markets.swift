import Foundation

public struct Instrument: Sendable, Identifiable, Hashable { public var id: String { ticker }; public var ticker, name, feed, flag: String; public init(_ t: String, _ n: String, _ f: String, _ g: String) { ticker = t; name = n; feed = f; flag = g } }
public enum Markets {
    public static let indices = [("SPX", "S&P 500", "^GSPC", "🇺🇸"), ("CCMP", "Nasdaq Composite", "^IXIC", "🇺🇸"), ("NDX", "Nasdaq 100", "^NDX", "🇺🇸"), ("INDU", "Dow Jones Industrial", "^DJI", "🇺🇸"), ("RTY", "Russell 2000", "^RUT", "🇺🇸"), ("VIX", "CBOE Volatility", "^VIX", "🇺🇸"), ("DAX", "DAX", "^GDAXI", "🇩🇪"), ("UKX", "FTSE 100", "^FTSE", "🇬🇧"), ("N225", "Nikkei 225", "^N225", "🇯🇵"), ("HSI", "Hang Seng", "^HSI", "🇭🇰"), ("KOSPI", "KOSPI Composite", "^KS11", "🇰🇷")].map { Instrument($0, $1, $2, $3) }
    public static let crypto = [("BTCUSD", "Bitcoin", "BTC-USD", "₿"), ("ETHUSD", "Ethereum", "ETH-USD", "Ξ"), ("SOLUSD", "Solana", "SOL-USD", "◎"), ("XRPUSD", "XRP", "XRP-USD", "✕")].map { Instrument($0, $1, $2, $3) }
    public static let macro = [("GC1", "Gold, $/oz", "GC=F", "Au"), ("CL1", "WTI crude, $/bbl", "CL=F", "Oi"), ("USGG10YR", "US 10Y yield, %", "^TNX", "🇺🇸"), ("DXY", "US Dollar Index", "DX-Y.NYB", "🇺🇸"), ("EURUSD", "Euro / dollar", "EURUSD=X", "🇪🇺"), ("USDJPY", "Dollar / yen", "JPY=X", "🇯🇵"), ("SI1", "Silver, $/oz", "SI=F", "Ag")].map { Instrument($0, $1, $2, $3) }
    public static let countries = ["USA": "^GSPC", "CAN": "^GSPTSE", "MEX": "^MXX", "BRA": "^BVSP", "GBR": "^FTSE", "DEU": "^GDAXI", "FRA": "^FCHI", "ESP": "^IBEX", "ITA": "FTSEMIB.MI", "NLD": "^AEX", "BEL": "^BFX", "CHE": "^SSMI", "SWE": "^OMX", "DNK": "^OMXC25", "NOR": "OBX.OL", "FIN": "^OMXH25", "POL": "WIG20.WA", "AUT": "^ATX", "PRT": "PSI20.LS", "GRC": "GD.AT", "TUR": "XU100.IS", "ISR": "^TA125.TA", "SAU": "^TASI.SR", "EGY": "^CASE30", "ZAF": "^J203.JO", "IND": "^NSEI", "CHN": "000001.SS", "JPN": "^N225", "KOR": "^KS11", "TWN": "^TWII", "AUS": "^AXJO", "NZL": "^NZ50", "MYS": "^KLSE", "IDN": "^JKSE", "THA": "^SET.BK", "PHL": "PSEI.PS", "VNM": "^VNINDEX.VN"]
    static let alias: [String: String] = Dictionary(uniqueKeysWithValues: (indices + crypto + macro).map { ($0.ticker, $0.feed) }).merging(["BTC": "BTC-USD", "ETH": "ETH-USD", "SOL": "SOL-USD", "XRP": "XRP-USD"]) { a, _ in a }
    public static func feed(_ t: String) -> String { alias[t.uppercased()] ?? t.uppercased() }
    static let named: [String: String] = Dictionary((indices + crypto + macro).map { ($0.feed, $0.ticker) }) { a, _ in a }
    /// The app's own name for a symbol, however it was typed: "btc", "BTC-USD" and "BTCUSD" are all BTCUSD.
    public static func ticker(_ s: String) -> String { let t = s.uppercased().trimmingCharacters(in: .whitespaces); return named[feed(t)] ?? t }

    /// What kind of thing a ticker is, as far as its name tells. Funds look like stocks until their details load.
    public enum Asset: String, Sendable { case stock, index, crypto, currency, future }
    public static func asset(_ ticker: String) -> Asset {
        let f = feed(ticker)
        if f.hasPrefix("^") || f == "DX-Y.NYB" { return .index }
        if f.hasSuffix("-USD") { return .crypto }
        if f.hasSuffix("=X") { return .currency }
        return f.hasSuffix("=F") ? .future : .stock
    }
    /// Names for tickers in the built-in lists, shorter than Yahoo's.
    public static let titles: [String: String] = Dictionary((indices + crypto + macro).map { ($0.ticker, $0.name) }) { a, _ in a }.merging([
        "HG=F": "Copper, $/lb", "PL=F": "Platinum, $/oz", "BZ=F": "Brent crude, $/bbl", "NG=F": "Natural gas", "ZC=F": "Corn", "ZW=F": "Wheat", "ZS=F": "Soybeans", "KC=F": "Coffee",
        "BNB-USD": "BNB", "DOGE-USD": "Dogecoin", "ADA-USD": "Cardano", "LINK-USD": "Chainlink", "AVAX-USD": "Avalanche", "LTC-USD": "Litecoin",
        "XLK": "Technology", "XLF": "Financials", "XLV": "Health care", "XLY": "Consumer cyclical", "XLC": "Communication", "XLI": "Industrials", "XLP": "Consumer staples", "XLE": "Energy", "XLU": "Utilities", "XLRE": "Real estate", "XLB": "Materials"]) { a, _ in a }

    /// The seven majors against the dollar. `usd` turns the quoted rate into dollars for one unit.
    public static let majors: [(code: String, ticker: String, usd: @Sendable (Double) -> Double)] = [
        ("EUR", "EURUSD", { $0 }), ("GBP", "GBPUSD=X", { $0 }), ("JPY", "USDJPY", { 1 / $0 }), ("CHF", "CHF=X", { 1 / $0 }), ("CAD", "CAD=X", { 1 / $0 }), ("AUD", "AUDUSD=X", { $0 }), ("CNY", "CNY=X", { 1 / $0 })]

    /// A stock exchange's trading hours, in its own time. Holidays are not known here.
    public struct Venue: Sendable, Identifiable {
        public var id: String { city }
        public let city, exchange, zone: String, open, close: Int, lunch: ClosedRange<Int>?
        public func local(_ now: Date) -> (hour: Int, minute: Int, weekday: Bool) {
            var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: zone)!
            let p = c.dateComponents([.hour, .minute, .weekday], from: now)
            return (p.hour!, p.minute!, (2...6).contains(p.weekday!))
        }
        /// "Open, 2h 5m left", "Lunch break", "Opens in 40m" or "Closed".
        public func state(_ now: Date) -> (open: Bool, text: String) {
            let l = local(now), m = l.hour * 60 + l.minute
            func span(_ n: Int) -> String { n >= 60 ? "\(n / 60)h \(n % 60)m" : "\(n)m" }
            guard l.weekday else { return (false, "Closed, weekend") }
            if let lunch, lunch.contains(m) { return (false, "Lunch, back in \(span(lunch.upperBound + 1 - m))") }
            if m >= open, m < close { return (true, "Open, \(span(close - m)) left") }
            return m < open ? (false, "Opens in \(span(open - m))") : (false, "Closed")
        }
    }
    public static let venues = [
        Venue(city: "New York", exchange: "NYSE, Nasdaq", zone: "America/New_York", open: 570, close: 960, lunch: nil), Venue(city: "London", exchange: "LSE", zone: "Europe/London", open: 480, close: 990, lunch: nil),
        Venue(city: "Frankfurt", exchange: "Xetra", zone: "Europe/Berlin", open: 540, close: 1050, lunch: nil), Venue(city: "Mumbai", exchange: "NSE, BSE", zone: "Asia/Kolkata", open: 555, close: 930, lunch: nil),
        Venue(city: "Hong Kong", exchange: "HKEX", zone: "Asia/Hong_Kong", open: 570, close: 960, lunch: 720...779), Venue(city: "Tokyo", exchange: "JPX", zone: "Asia/Tokyo", open: 540, close: 930, lunch: 690...749)]

    public static func kind(_ t: String) -> String { crypto.contains { $0.ticker == t } ? "Crypto" : ["GC1", "SI1", "CL1"].contains(t) ? "Commodities" : macro.contains { $0.ticker == t } ? "Macro" : "Equities" }

    /// Official 10-year yield; a daily close. The key never appears in an error.
    public static func fred(_ key: String) async throws -> Quote { do {
        let v = try await Net.json("https://api.stlouisfed.org/fred/series/observations", ["series_id": "DGS10", "api_key": key, "file_type": "json", "sort_order": "desc", "limit": "10"])["observations"].array.filter { $0["value"].double != nil }; guard v.count > 1, let a = v[0]["value"].double, let b = v[1]["value"].double, let d = v[0]["date"].string else { throw FeedError("") }
        return Quote(symbol: "USGG10YR", name: "US 10Y yield", last: a, chg: a - b, pct: (a - b) / b * 100, ts: Double(Day.time(d)), source: "FRED") } catch { throw FeedError("FRED did not accept the request. Check the key in Settings.") } }
    /// Real-time US stock prices with a free Finnhub key.
    public static func finnhub(_ s: [String], _ key: String) async -> [String: Quote] { let r = await Net.each(s, width: 3) { x -> Quote? in let j = try await Net.json("https://finnhub.io/api/v1/quote", ["symbol": x], headers: ["X-Finnhub-Token": key]); guard let c = j["c"].double, c > 0, let d = j["d"].double, let p = j["dp"].double, let t = j["t"].double else { return nil }; return Quote(symbol: x, last: c, chg: d, pct: p, ts: t, source: "Finnhub") }; return Dictionary(r.compactMap { $0 }.map { ($0.symbol, $0) }) { a, _ in a } }

    public struct Country: Sendable, Identifiable { public var id: String { iso + name }; public var iso, name: String, rings: [[(Double, Double)]] }
    public static let world: [Country] = { guard let d = try? Data(contentsOf: Paths.resources.appendingPathComponent("world.json")), let j = try? JSON(data: d) else { return [] }; return j.array.map { c in Country(iso: c["iso"].string ?? "", name: c["name"].string ?? "", rings: c["rings"].array.map { r in let v = r.array.compactMap(\.double); return stride(from: 0, to: v.count - 1, by: 2).map { (v[$0], v[$0 + 1]) } }) } }()
}
