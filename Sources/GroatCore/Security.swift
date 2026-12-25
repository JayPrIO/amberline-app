import Foundation

/// Everything Yahoo knows about one stock, fund, index, coin or currency, from a single request.
public struct Security: Sendable {
    public struct Rating: Sendable, Identifiable { public var id: String; public var date: Double, firm, from, to, action: String, target: Double? }
    public struct Quarter: Sendable, Identifiable { public var id: Double { end }; public var end: Double, actual, expected, surprise: Double? }
    public struct Holder: Sendable, Identifiable { public var id: String { name }; public var name: String, share, change, value: Double? }
    public struct Insider: Sendable, Identifiable { public var id: String; public var date: Double, name, role, text: String, value: Double? }
    public struct Holding: Sendable, Identifiable { public var id: String { symbol + name }; public var symbol, name: String, share: Double }
    public struct Votes: Sendable { public var strongBuy, buy, hold, sell, strongSell: Int; public var total: Int { strongBuy + buy + hold + sell + strongSell } }

    public var symbol, name, type, exchange, currency: String
    public var summary, sector, industry, site, country: String, staff: Int?
    public var numbers: [String: Double]          // see `Security.fields`
    public var votes: Votes?, ratings: [Rating], quarters: [Quarter]
    public var nextEarnings, exDividend, dividendDate: Double?, earningsIsGuess: Bool
    public var holders: [Holder], insiders: [Insider]
    public var holdings: [Holding], sectors: [Holding], family: String, fee, assets: Double?

    public var isFund: Bool { type == "ETF" || type == "MUTUALFUND" }

    static let sectorNames = ["realestate": "Real estate", "consumer_cyclical": "Consumer cyclical", "basic_materials": "Materials", "consumer_defensive": "Consumer defensive", "technology": "Technology", "communication_services": "Communication", "financial_services": "Financials", "utilities": "Utilities", "industrials": "Industrials", "energy": "Energy", "healthcare": "Health care"]
    /// Where each number sits in the answer.
    static let fields: [(key: String, module: String, name: String)] = [
        ("cap", "price", "marketCap"), ("volume", "summaryDetail", "volume"), ("avgVolume", "summaryDetail", "averageVolume"),
        ("open", "summaryDetail", "open"), ("prev", "summaryDetail", "previousClose"), ("low", "summaryDetail", "dayLow"), ("high", "summaryDetail", "dayHigh"),
        ("low52", "summaryDetail", "fiftyTwoWeekLow"), ("high52", "summaryDetail", "fiftyTwoWeekHigh"), ("d50", "summaryDetail", "fiftyDayAverage"), ("d200", "summaryDetail", "twoHundredDayAverage"),
        ("bid", "summaryDetail", "bid"), ("ask", "summaryDetail", "ask"), ("bidSize", "summaryDetail", "bidSize"), ("askSize", "summaryDetail", "askSize"),
        ("pe", "summaryDetail", "trailingPE"), ("forwardPE", "summaryDetail", "forwardPE"), ("yield", "summaryDetail", "dividendYield"), ("dividend", "summaryDetail", "dividendRate"), ("payout", "summaryDetail", "payoutRatio"), ("beta", "summaryDetail", "beta"),
        ("eps", "defaultKeyStatistics", "trailingEps"), ("forwardEPS", "defaultKeyStatistics", "forwardEps"), ("peg", "defaultKeyStatistics", "pegRatio"), ("pb", "defaultKeyStatistics", "priceToBook"), ("evEbitda", "defaultKeyStatistics", "enterpriseToEbitda"), ("evSales", "defaultKeyStatistics", "enterpriseToRevenue"),
        ("shares", "defaultKeyStatistics", "sharesOutstanding"), ("float", "defaultKeyStatistics", "floatShares"), ("short", "defaultKeyStatistics", "shortPercentOfFloat"), ("shortDays", "defaultKeyStatistics", "shortRatio"),
        ("targetLow", "financialData", "targetLowPrice"), ("target", "financialData", "targetMeanPrice"), ("targetHigh", "financialData", "targetHighPrice"), ("analysts", "financialData", "numberOfAnalystOpinions"),
        ("grossMargin", "financialData", "grossMargins"), ("operatingMargin", "financialData", "operatingMargins"), ("profitMargin", "financialData", "profitMargins"), ("roe", "financialData", "returnOnEquity"), ("growth", "financialData", "revenueGrowth"), ("revenue", "financialData", "totalRevenue"),
        ("insiders", "majorHoldersBreakdown", "insidersPercentHeld"), ("institutions", "majorHoldersBreakdown", "institutionsPercentHeld"), ("supply", "summaryDetail", "circulatingSupply"), ("maxSupply", "summaryDetail", "maxSupply")]

    static let modules = "assetProfile,summaryDetail,financialData,defaultKeyStatistics,earningsHistory,calendarEvents,recommendationTrend,upgradeDowngradeHistory,majorHoldersBreakdown,institutionOwnership,insiderTransactions,topHoldings,fundProfile,quoteType,price"

    init(_ s: String, _ r: JSON) {
        func n(_ j: JSON) -> Double? { j["raw"].double ?? j.double }
        func words(_ j: JSON) -> String { j.string ?? "" }
        let about = r["assetProfile"], price = r["price"], kind = r["quoteType"]
        symbol = s; type = words(kind["quoteType"]); currency = price["currency"].string ?? "USD"
        name = price["longName"].string ?? price["shortName"].string ?? kind["longName"].string ?? s
        exchange = price["exchangeName"].string ?? words(kind["exchange"])
        summary = about["longBusinessSummary"].string ?? words(about["description"])
        sector = words(about["sector"]); industry = words(about["industry"]); site = words(about["website"]); country = words(about["country"]); staff = about["fullTimeEmployees"].int

        numbers = [:]
        for f in Self.fields { if let v = n(r[f.module][f.name]) { numbers[f.key] = v } }

        let now = r["recommendationTrend"]["trend"].array.first { $0["period"].string == "0m" }
        votes = now.map { t in Votes(strongBuy: t["strongBuy"].int ?? 0, buy: t["buy"].int ?? 0, hold: t["hold"].int ?? 0, sell: t["sell"].int ?? 0, strongSell: t["strongSell"].int ?? 0) }.flatMap { $0.total > 0 ? $0 : nil }
        ratings = r["upgradeDowngradeHistory"]["history"].array.prefix(40).enumerated().compactMap { i, x in
            guard let d = x["epochGradeDate"].double, let firm = x["firm"].string else { return nil }
            return Rating(id: "\(i)", date: d, firm: firm, from: words(x["fromGrade"]), to: words(x["toGrade"]), action: words(x["action"]), target: x["currentPriceTarget"].double.flatMap { $0 > 0 ? $0 : nil })
        }
        quarters = r["earningsHistory"]["history"].array.compactMap { x in n(x["quarter"]).map { Quarter(end: $0, actual: n(x["epsActual"]), expected: n(x["epsEstimate"]), surprise: n(x["surprisePercent"])) } }.sorted { $0.end < $1.end }

        let dates = r["calendarEvents"]
        nextEarnings = n(dates["earnings"]["earningsDate"][0]); earningsIsGuess = dates["earnings"]["isEarningsDateEstimate"].bool ?? false
        exDividend = n(dates["exDividendDate"]); dividendDate = n(dates["dividendDate"])
        if let v = n(dates["earnings"]["earningsAverage"]) { numbers["nextEPS"] = v }
        if let v = n(dates["earnings"]["revenueAverage"]) { numbers["nextRevenue"] = v }

        holders = r["institutionOwnership"]["ownershipList"].array.compactMap { x in x["organization"].string.map { Holder(name: $0, share: n(x["pctHeld"]), change: n(x["pctChange"]), value: n(x["value"])) } }
        insiders = r["insiderTransactions"]["transactions"].array.prefix(40).enumerated().compactMap { i, x in
            guard let d = n(x["startDate"]), let who = x["filerName"].string else { return nil }
            return Insider(id: "\(i)", date: d, name: who.capitalized, role: words(x["filerRelation"]), text: words(x["transactionText"]), value: n(x["value"]))
        }

        let top = r["topHoldings"], fund = r["fundProfile"]
        holdings = top["holdings"].array.compactMap { x in n(x["holdingPercent"]).map { Holding(symbol: words(x["symbol"]), name: words(x["holdingName"]), share: $0) } }
        sectors = top["sectorWeightings"].array.compactMap { x in
            x.dict.first.flatMap { k, v in n(v).map { Holding(symbol: k, name: Self.sectorNames[k] ?? k.capitalized, share: $0) } }
        }.filter { $0.share > 0 }.sorted { $0.share > $1.share }
        family = words(fund["family"]); fee = n(fund["feesExpensesInvestment"]["annualReportExpenseRatio"]); assets = n(r["summaryDetail"]["totalAssets"])
    }
}

public struct OptionChain: Sendable {
    public struct Contract: Sendable, Identifiable { public var id: String; public var strike: Double, last, bid, ask, change, iv: Double?, volume, open: Int, inMoney: Bool }
    public var expiries: [Int], expiry: Int, price: Double, calls, puts: [Contract]
}

public struct Found: Sendable, Identifiable, Equatable {
    public var id: String { ticker }
    public var ticker, name, type: String
    public init(ticker: String, name: String, type: String) { self.ticker = ticker; self.name = name; self.type = type }
}

extension Yahoo {
    public func security(_ ticker: String) async throws -> Security {
        let f = Markets.feed(ticker); guard let e = f.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { throw FeedError("Unknown ticker") }
        let r = try await signed("https://query2.finance.yahoo.com/v10/finance/quoteSummary/\(e)", ["modules": Security.modules])["quoteSummary"]["result"][0]
        guard r["price"].exists || r["quoteType"].exists else { throw FeedError("Nothing was found for \(ticker)") }
        return Security(ticker, r)
    }

    public func options(_ ticker: String, expiry: Int?) async throws -> OptionChain {
        guard let e = Markets.feed(ticker).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { throw FeedError("Unknown ticker") }
        let r = try await signed("https://query2.finance.yahoo.com/v7/finance/options/\(e)", expiry.map { ["date": "\($0)"] } ?? [:])["optionChain"]["result"][0], x = r["options"][0]
        func side(_ k: String) -> [OptionChain.Contract] {
            x[k].array.compactMap { c in
                guard let id = c["contractSymbol"].string, let s = c["strike"].double else { return nil }
                return .init(id: id, strike: s, last: c["lastPrice"].double, bid: c["bid"].double, ask: c["ask"].double, change: c["change"].double, iv: c["impliedVolatility"].double, volume: c["volume"].int ?? 0, open: c["openInterest"].int ?? 0, inMoney: c["inTheMoney"].bool ?? false)
            }
        }
        let dates = r["expirationDates"].array.compactMap(\.int); guard !dates.isEmpty else { throw FeedError("\(ticker) has no listed options") }
        return OptionChain(expiries: dates, expiry: x["expirationDate"].int ?? dates[0], price: r["quote"]["regularMarketPrice"].double ?? 0, calls: side("calls"), puts: side("puts"))
    }

    /// Companies people look at together, by Yahoo's count.
    public nonisolated func peers(_ ticker: String) async throws -> [String] {
        guard let e = Markets.feed(ticker).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return [] }
        return try await Net.json("https://query2.finance.yahoo.com/v6/finance/recommendationsbysymbol/\(e)")["finance"]["result"][0]["recommendedSymbols"].array.compactMap { $0["symbol"].string }.map(Markets.ticker)
    }

    public nonisolated func find(_ text: String) async throws -> [Found] {
        try await Net.json("https://query1.finance.yahoo.com/v1/finance/search", ["q": text, "quotesCount": "8", "newsCount": "0"])["quotes"].array.compactMap { x in
            guard let s = x["symbol"].string else { return nil }
            return Found(ticker: Markets.ticker(s), name: x["shortname"].string ?? x["longname"].string ?? "", type: (x["quoteType"].string ?? "").capitalized)
        }
    }

    /// Dividends paid, oldest first, in the share's own currency.
    public nonisolated func dividends(_ ticker: String) async throws -> [(t: Int, amount: Double)] {
        guard let e = Markets.feed(ticker).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return [] }
        let r = try await Net.json("https://query1.finance.yahoo.com/v8/finance/chart/\(e)", ["range": "10y", "interval": "3mo", "events": "div"])["chart"]["result"][0]
        return r["events"]["dividends"].dict.values.compactMap { x in x["date"].int.flatMap { t in x["amount"].double.map { (t, $0) } } }.sorted { $0.t < $1.t }
    }
}

extension Yahoo {
    /// Today's prices in 15-minute steps for many tickers at once, for small line charts.
    public nonisolated func sparks(_ tickers: [String]) async throws -> [String: (before: Double, points: [Double])] {
        let feeds = Dictionary(tickers.map { (Markets.feed($0), $0) }) { a, _ in a }, all = feeds.keys.sorted()
        let parts = stride(from: 0, to: all.count, by: 20).map { Array(all[$0..<min($0 + 20, all.count)]) }
        let got = await Net.each(parts, width: 2) { part -> [(String, Double, [Double])] in
            let j = try await Net.json("https://query1.finance.yahoo.com/v7/finance/spark", ["symbols": part.joined(separator: ","), "range": "1d", "interval": "15m"])
            return j["spark"]["result"].array.compactMap { x in
                let r = x["response"][0], c = r["indicators"]["quote"][0]["close"].array.compactMap(\.double)
                guard let s = x["symbol"].string, let before = r["meta"]["chartPreviousClose"].double, c.count > 1 else { return nil }
                return (s, before, c)
            }
        }
        guard !got.isEmpty || all.isEmpty else { throw FeedError("Yahoo did not answer") }
        return Dictionary(got.flatMap { $0 }.compactMap { s, b, p in feeds[s].map { ($0, (before: b, points: p)) } }) { a, _ in a }
    }
}
