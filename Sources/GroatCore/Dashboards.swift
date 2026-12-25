import Foundation

/// Every widget the dashboard can show.
public enum WidgetKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case quote, chart, about, news, financials, earnings, analysts, dividends, options, holders, fund, peers, technicals, seasonality, volatility, risk, book, trades
    case watchlist, compare, correlation, movers, sectors, heatmap, world, indices, currencies, yields, commodities, coins
    case economy, results, listings
    case forecast, orderflow, funding, liquidations, signals, bot
    case portfolio, alerts, log, reports, scanner, notes, clocks, converter

    public var id: String { rawValue }
    public enum Group: String, CaseIterable, Sendable { case ticker = "Selected ticker", lists = "Lists and markets", calendar = "Calendars", bitcoin = "Bitcoin", yours = "Yours" }

    /// What it is, in the gallery and in the command line.
    public struct Info: Sendable {
        public var code, title, about: String, group: Group, size, least: (w: Int, h: Int)
        /// The kinds of ticker it can show, or nil when it does not follow one.
        public var shows: [Markets.Asset]?
    }

    public var info: Info {
        let all: [Markets.Asset] = [.stock, .index, .crypto, .currency, .future], shares: [Markets.Asset] = [.stock]
        func i(_ code: String, _ title: String, _ about: String, _ g: Group, _ size: (Int, Int), _ least: (Int, Int), _ shows: [Markets.Asset]? = nil) -> Info {
            Info(code: code, title: title, about: about, group: g, size: size, least: least, shows: shows)
        }
        switch self {
        case .quote: return i("QUOT", "Quote", "Price, change, day and year range, volume and key numbers", .ticker, (3, 7), (2, 3), all)
        case .chart: return i("GP", "Price chart", "Candles or a line, with averages, volume, RSI and MACD", .ticker, (6, 11), (3, 5), all)
        case .about: return i("DES", "Description", "What it is and does, its industry, size and valuation", .ticker, (4, 9), (3, 4), all)
        case .news: return i("CN", "News", "Headlines for one ticker or a whole market", .ticker, (4, 9), (3, 4), all)
        case .financials: return i("FA", "Financials", "Four years of revenue, margins, profit and cash", .ticker, (5, 9), (3, 5), shares)
        case .earnings: return i("ERN", "Earnings", "The next report, and results against expectations", .ticker, (4, 8), (3, 5), shares)
        case .analysts: return i("ANR", "Analyst ratings", "Buy, hold and sell counts, price targets and recent changes", .ticker, (4, 9), (3, 5), shares)
        case .dividends: return i("DVD", "Dividends", "Yield, dates and ten years of payments", .ticker, (4, 7), (3, 4), shares)
        case .options: return i("OMON", "Options chain", "Calls and puts for every expiry date", .ticker, (6, 10), (4, 5), [.stock, .index])
        case .holders: return i("HDS", "Holders", "The biggest institutions, and what insiders bought and sold", .ticker, (4, 9), (3, 5), shares)
        case .fund: return i("ETF", "Fund holdings", "What a fund owns, its sectors and its fee", .ticker, (4, 9), (3, 5), shares)
        case .peers: return i("RV", "Peers", "Similar companies side by side", .ticker, (5, 6), (3, 4), shares)
        case .technicals: return i("TECH", "Technicals", "Common indicators in plain words", .ticker, (4, 7), (3, 4), all)
        case .seasonality: return i("SEAG", "Seasonality", "The change in every month of the last ten years", .ticker, (6, 8), (5, 4), all)
        case .volatility: return i("HVG", "Volatility", "How much it has been moving, over one and three months", .ticker, (4, 6), (3, 4), all)
        case .risk: return i("RISK", "Risk", "Beta, biggest fall and best and worst days in a year", .ticker, (3, 6), (2, 3), all)
        case .book: return i("MBD", "Order book", "Live buy and sell orders for a coin", .ticker, (3, 9), (2, 5), [.crypto])
        case .trades: return i("QR", "Trades", "The latest trades in a coin, as they happen", .ticker, (3, 9), (2, 4), [.crypto])
        case .watchlist: return i("WLST", "Watchlist", "Your own list. Click a row to send it to the other widgets", .lists, (3, 10), (2, 3))
        case .compare: return i("CMPR", "Compare", "Several tickers on one chart, all starting from zero", .lists, (6, 9), (3, 5))
        case .correlation: return i("CORR", "Correlation", "How closely tickers move together", .lists, (5, 7), (3, 4))
        case .movers: return i("MOST", "Movers", "Today's biggest gains, falls and volumes", .lists, (4, 9), (3, 4))
        case .sectors: return i("SECT", "Sectors", "How each part of the US market is doing", .lists, (4, 8), (3, 4))
        case .heatmap: return i("IMAP", "Market map", "The S&P 500 by size and today's change", .lists, (6, 10), (4, 5))
        case .world: return i("WMAP", "World map", "Every country's main index", .lists, (5, 8), (3, 4))
        case .indices: return i("WEI", "World indices", "Eleven indices from the S&P 500 to the KOSPI", .lists, (4, 9), (2, 4))
        case .currencies: return i("FXC", "Currencies", "Eight major currencies against each other", .lists, (6, 7), (4, 4))
        case .yields: return i("YCRV", "Yield curve", "US Treasury rates now, a month ago and a year ago", .lists, (5, 8), (3, 4))
        case .commodities: return i("GLCO", "Commodities", "Energy, metals and crops", .lists, (3, 9), (2, 4))
        case .coins: return i("CRYP", "Crypto", "The biggest coins", .lists, (3, 9), (2, 4))
        case .economy: return i("ECO", "Economic calendar", "This week's releases, with what is expected", .calendar, (5, 9), (3, 4))
        case .results: return i("EVTS", "Earnings calendar", "Which companies report over the next days", .calendar, (4, 9), (3, 4))
        case .listings: return i("IPO", "New listings", "Companies about to go public", .calendar, (4, 6), (3, 3))
        case .forecast: return i("FCST", "Bitcoin forecast", "The last day and 100 simulated paths. A guess, not a prediction", .bitcoin, (6, 8), (4, 5))
        case .orderflow: return i("FLOW", "Order book heatmap", "Where big Bitcoin orders have been waiting", .bitcoin, (7, 11), (4, 6))
        case .funding: return i("FUND", "Funding", "Funding rates and open interest on five exchanges", .bitcoin, (3, 5), (2, 4))
        case .liquidations: return i("LIQ", "Liquidations", "Bitcoin positions closed by force", .bitcoin, (4, 7), (3, 4))
        case .signals: return i("SIG", "Signals", "Three indicators, a score and how often it was right", .bitcoin, (4, 6), (3, 4))
        case .bot: return i("BOT", "Paper bot", "The bot's pretend account and open positions", .bitcoin, (4, 6), (3, 4))
        case .portfolio: return i("PRTU", "Portfolio", "What you own and how it is doing. Typed in by you, kept on this Mac", .yours, (6, 8), (3, 4))
        case .alerts: return i("ALRT", "Price alerts", "Your price alerts and how far away they are", .yours, (4, 7), (3, 4))
        case .log: return i("LOG", "Alert log", "Everything the app has flagged", .yours, (4, 6), (3, 3))
        case .reports: return i("RPT", "AI reports", "Your stock reports and their ratings", .yours, (4, 6), (3, 3))
        case .scanner: return i("SCAN", "Scanner", "The daily ranking of the S&P 500", .yours, (4, 9), (3, 4))
        case .notes: return i("NOTE", "Notes", "Your own text", .yours, (3, 6), (2, 3))
        case .clocks: return i("TIME", "Market hours", "Local time in six cities, and which markets are open", .yours, (3, 7), (2, 4))
        case .converter: return i("FXCA", "Converter", "Between currencies, coins and gold", .yours, (3, 4), (2, 4))
        }
    }

    /// Whether its colour does anything: it shows the colour's ticker, or clicking a row changes it.
    public var usesColour: Bool { info.shows != nil || [.watchlist, .coins, .commodities, .indices, .movers, .sectors, .heatmap, .results, .scanner, .portfolio].contains(self) }

    public static func named(_ code: String) -> WidgetKind? { allCases.first { $0.info.code == code } }
}

/// Widgets with the same colour show the same ticker.
public enum Channel: String, Codable, CaseIterable, Sendable { case gold, blue, green }

public struct BoardWidget: Tiled, Codable, Equatable, Sendable {
    /// Choices that only some widgets use. All optional, so old files keep working when more are added.
    public struct Choices: Codable, Equatable, Sendable {
        public var tickers: [String]?, range, style, lower, topic, text, sort, side: String?, averages: [Int]?
        public init() {}
    }
    public var id = UUID(), kind: WidgetKind, rect: GridRect, link: Channel? = .gold
    /// Its own ticker, used when it follows no colour.
    public var ticker: String?
    public var choices = Choices()

    public init(_ kind: WidgetKind, _ rect: GridRect? = nil, link: Channel? = .gold, ticker: String? = nil) {
        self.kind = kind; self.rect = rect ?? GridRect(0, 0, kind.info.size.w, kind.info.size.h); self.link = link; self.ticker = ticker
    }
    public var least: (w: Int, h: Int) { kind.info.least }

    enum CodingKeys: String, CodingKey { case id, kind, rect, link, ticker, choices }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        kind = try c.decode(WidgetKind.self, forKey: .kind); rect = try c.decode(GridRect.self, forKey: .rect)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID(); link = try? c.decode(Channel.self, forKey: .link)
        ticker = try? c.decode(String.self, forKey: .ticker); choices = (try? c.decode(Choices.self, forKey: .choices)) ?? Choices()
    }
}

public struct Dashboard: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID(), name: String, widgets: [BoardWidget], tickers: [String: String], locked = false

    public init(_ name: String, _ widgets: [BoardWidget], gold: String = "NVDA", blue: String = "BTCUSD", green: String = "SPY") {
        self.name = name; self.widgets = TileGrid.settle(widgets)
        tickers = [Channel.gold.rawValue: gold, Channel.blue.rawValue: blue, Channel.green.rawValue: green]
    }

    enum CodingKeys: String, CodingKey { case id, name, widgets, tickers, locked }
    /// A widget this version does not know, from a newer one, is skipped. The rest of the dashboard survives.
    private struct Maybe: Decodable { let widget: BoardWidget?; init(from d: Decoder) throws { widget = try? BoardWidget(from: d) } }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name); id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        widgets = TileGrid.settle((try c.decode([Maybe].self, forKey: .widgets)).compactMap(\.widget))
        tickers = (try? c.decode([String: String].self, forKey: .tickers)) ?? [:]; locked = (try? c.decode(Bool.self, forKey: .locked)) ?? false
    }

    public func ticker(for w: BoardWidget) -> String { w.link.map { ticker($0) } ?? w.ticker ?? ticker(.gold) }
    public func ticker(_ l: Channel) -> String { tickers[l.rawValue] ?? "NVDA" }
    /// Every ticker its widgets need prices for.
    public var wanted: Set<String> {
        var all = Set(widgets.filter { $0.kind.info.shows != nil }.map { ticker(for: $0) })
        for w in widgets { all.formUnion(w.choices.tickers ?? w.kind.starters) }
        return all
    }
    /// The colours in use, in a fixed order.
    public var links: [Channel] { Channel.allCases.filter { l in widgets.contains { $0.link == l && $0.kind.info.shows != nil } } }

    /// An earlier layout with today's content: undoing a move must not bring back old notes, settings or tickers.
    public func keeping(_ now: Dashboard?) -> Dashboard {
        guard let now else { return self }
        var old = self
        old.name = now.name
        old.tickers = now.tickers
        for i in old.widgets.indices {
            guard let w = now.widgets.first(where: { $0.id == old.widgets[i].id }) else { continue }
            old.widgets[i].choices = w.choices
            old.widgets[i].ticker = w.ticker
            old.widgets[i].link = w.link
        }
        return old
    }

    public mutating func add(_ kind: WidgetKind) -> BoardWidget {
        var w = BoardWidget(kind); w.rect = TileGrid.spot(in: widgets, w: w.rect.w, h: w.rect.h)
        widgets = TileGrid.settle(widgets + [w]); return w
    }
}

extension WidgetKind {
    /// Tickers a list starts with, or always shows.
    public var starters: [String] {
        switch self {
        case .watchlist: ["NVDA", "AAPL", "MSFT", "AMZN", "GOOGL", "META", "TSLA", "SPY", "QQQ", "BTCUSD", "ETHUSD"]
        case .compare: ["SPY", "QQQ", "GC1", "BTCUSD"]
        case .correlation: ["SPY", "QQQ", "TLT", "GC1", "BTCUSD"]
        case .coins: ["BTCUSD", "ETHUSD", "XRPUSD", "BNB-USD", "SOLUSD", "DOGE-USD", "ADA-USD", "LINK-USD", "AVAX-USD", "LTC-USD"]
        case .commodities: ["GC1", "SI1", "HG=F", "PL=F", "CL1", "BZ=F", "NG=F", "ZC=F", "ZW=F", "ZS=F", "KC=F"]
        case .sectors: ["XLK", "XLF", "XLV", "XLY", "XLC", "XLI", "XLP", "XLE", "XLU", "XLRE", "XLB"]
        case .currencies: Markets.majors.map(\.ticker)
        case .converter: Markets.majors.map(\.ticker) + ["INRUSD=X", "BTCUSD", "ETHUSD", "GC1"]
        default: []
        }
    }
}

/// Ready-made dashboards to start from.
public enum Template: String, CaseIterable, Sendable, Identifiable {
    case overview = "Overview", company = "Company", fund = "Fund", crypto = "Crypto", macro = "Macro", yours = "My money", empty = "Empty"
    public var id: String { rawValue }

    public var about: String {
        switch self {
        case .overview: "A watchlist, one ticker in detail, and the wider market"
        case .company: "Everything about one stock"
        case .fund: "What an ETF owns, costs and how it behaves"
        case .crypto: "Coins, order books and Bitcoin's order flow"
        case .macro: "Countries, rates, currencies and the calendar"
        case .yours: "Your portfolio, alerts, calendar and notes"
        case .empty: "Start with a blank page"
        }
    }

    public func make() -> Dashboard {
        func w(_ k: WidgetKind, _ x: Int, _ y: Int, _ wide: Int, _ high: Int, _ link: Channel? = .gold, _ edit: (inout BoardWidget) -> Void = { _ in }) -> BoardWidget {
            var t = BoardWidget(k, GridRect(x, y, wide, high), link: link); edit(&t); return t
        }
        switch self {
        case .overview:
            return Dashboard(rawValue, [w(.watchlist, 0, 0, 3, 11), w(.chart, 3, 0, 6, 11), w(.quote, 9, 0, 3, 7), w(.alerts, 9, 7, 3, 4),
                                        w(.news, 0, 11, 5, 9), w(.indices, 5, 11, 3, 9), w(.movers, 8, 11, 4, 9),
                                        w(.economy, 0, 20, 5, 8), w(.sectors, 5, 20, 3, 8), w(.yields, 8, 20, 4, 8)])
        case .company:
            return Dashboard(rawValue, [w(.chart, 0, 0, 6, 11), w(.quote, 6, 0, 3, 7), w(.risk, 6, 7, 3, 4), w(.about, 9, 0, 3, 11),
                                        w(.financials, 0, 11, 5, 9), w(.earnings, 5, 11, 4, 9), w(.analysts, 9, 11, 3, 9),
                                        w(.peers, 0, 20, 5, 6), w(.news, 5, 20, 4, 9), w(.holders, 9, 20, 3, 9), w(.dividends, 0, 26, 5, 7),
                                        w(.options, 5, 29, 7, 10), w(.technicals, 0, 33, 5, 7), w(.seasonality, 0, 40, 7, 8), w(.volatility, 7, 39, 5, 9)])
        case .fund:
            return Dashboard(rawValue, [w(.chart, 0, 0, 6, 11), w(.quote, 6, 0, 3, 11), w(.fund, 9, 0, 3, 20),
                                        w(.about, 0, 11, 5, 9), w(.dividends, 5, 11, 4, 9),
                                        w(.compare, 0, 20, 6, 9) { $0.choices.tickers = ["SPY", "QQQ", "IWM", "EFA", "TLT", "GLD"] }, w(.risk, 6, 20, 3, 9), w(.news, 9, 20, 3, 9),
                                        w(.seasonality, 0, 29, 7, 9), w(.volatility, 7, 29, 5, 9)], gold: "SPY")
        case .crypto:
            return Dashboard(rawValue, [w(.coins, 0, 0, 3, 10), w(.chart, 3, 0, 6, 10), w(.book, 9, 0, 3, 10),
                                        w(.orderflow, 0, 10, 7, 11), w(.trades, 7, 10, 2, 11), w(.funding, 9, 10, 3, 5), w(.signals, 9, 15, 3, 6),
                                        w(.forecast, 0, 21, 5, 8), w(.liquidations, 5, 21, 4, 8), w(.news, 9, 21, 3, 8) { $0.choices.topic = "Crypto" }], gold: "BTCUSD")
        case .macro:
            return Dashboard(rawValue, [w(.world, 0, 0, 5, 9), w(.indices, 5, 0, 3, 9), w(.economy, 8, 0, 4, 9),
                                        w(.yields, 0, 9, 5, 8), w(.currencies, 5, 9, 7, 8),
                                        w(.heatmap, 0, 17, 6, 10), w(.sectors, 6, 17, 3, 10), w(.commodities, 9, 17, 3, 10),
                                        w(.compare, 0, 27, 6, 9), w(.news, 6, 27, 6, 9) { $0.choices.topic = "Macro" }], gold: "SPY")
        case .yours:
            return Dashboard(rawValue, [w(.portfolio, 0, 0, 7, 9), w(.alerts, 7, 0, 5, 9), w(.watchlist, 0, 9, 3, 10), w(.chart, 3, 9, 6, 10), w(.results, 9, 9, 3, 10),
                                        w(.correlation, 0, 19, 5, 7), w(.notes, 5, 19, 3, 7), w(.clocks, 8, 19, 2, 7), w(.converter, 10, 19, 2, 7)])
        case .empty: return Dashboard("Dashboard", [])
        }
    }
}

/// Something you own, typed in by hand. Groat has no link to any account.
public struct Holding: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID(), ticker: String, amount, cost: Double
    public init(_ ticker: String, amount: Double, cost: Double) { self.ticker = ticker; self.amount = amount; self.cost = cost }
    public func worth(_ price: Double) -> Double { amount * price }
    public func gain(_ price: Double) -> Double { amount * (price - cost) }
}
