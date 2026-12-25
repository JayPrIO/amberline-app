import GroatCore
import AppKit
import SwiftUI

/// Developer aid: draws dashboards and widgets into pictures. Runs only when GROAT_SHOTS is set and GROAT_ONLY asks for them.
@MainActor enum BoardShots {
    static func save(_ view: some View, _ size: CGSize, wait: Double, to file: String) async {
        let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: -9000, y: 0), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingView(rootView: view.environment(Desk.shared).preferredColorScheme(.dark).frame(width: size.width, height: size.height).background(T.bg))
        w.contentView = host
        w.orderBack(nil)
        try? await Task.sleep(for: .seconds(wait))
        if let r = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: r)
            try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: file))
        }
        w.orderOut(nil)
    }

    /// Every starter dashboard, full length.
    static func templates(_ dir: String) async {
        let b = Desk.shared.boards
        for t in Template.allCases {
            b.open(t)
            Desk.shared.wantPrices()
            let rows = CGFloat(b.board.widgets.map(\.rect.bottom).max() ?? 16)
            await save(DashboardPage().padding(8), CGSize(width: 1290, height: rows * BoardGrid.row + 48), wait: 9, to: "\(dir)/board-\(t.rawValue).png")
        }
    }

    /// Sheets, popovers, a filled portfolio, and one dashboard at three window widths.
    static func screens(_ dir: String) async {
        let d = Desk.shared
        d.holdings = [Holding("NVDA", amount: 10, cost: 100), Holding("SAP.DE", amount: 5, cost: 150), Holding("BTCUSD", amount: 0.1, cost: 60000), Holding("RELIANCE.NS", amount: 10, cost: 1200), Holding("VOD.L", amount: 1000, cost: 70)]
        d.priceAlerts = [PriceAlert("NVDA", .above, 150, note: "sell half"), PriceAlert("NVDA", .below, 130), PriceAlert("BTCUSD", .downToday, 5, repeats: true), PriceAlert("AAPL", .above, 1)]
        d.wantPrices()
        try? await Task.sleep(for: .seconds(3))
        try? await d.loadQuotes()
        for (h, c) in d.holdings.map({ ($0, d.details[$0.ticker]?.currency ?? "?") }) { print(h.ticker, c, d.quote(h.ticker)?.last ?? 0, "worth $", d.dollars(h.worth(d.quote(h.ticker)?.last ?? 0), h.ticker) ?? -1) }
        d.boards.open(.yours)
        for wide in [808.0, 1290, 1800] { await save(DashboardPage().padding(8), CGSize(width: wide, height: 860), wait: 4, to: "\(dir)/screen-money-\(Int(wide)).png") }
        let chart = d.boards.board.widgets.first { $0.kind == .chart }!, list = d.boards.board.widgets.first { $0.kind == .watchlist }!
        await save(Gallery(), CGSize(width: 930, height: 660), wait: 1, to: "\(dir)/screen-gallery.png")
        let small = HStack(alignment: .top, spacing: 20) { AlertSheet(ticker: "NVDA"); WidgetSettings(w: chart); WidgetSettings(w: list); HoldingForm(old: d.holdings[0], show: {}) {} }.padding(20)
        await save(small, CGSize(width: 1750, height: 520), wait: 1, to: "\(dir)/screen-sheets.png")
        d.boards.show(.options, "NVDA")
        await save(DashboardPage().padding(8), CGSize(width: 1290, height: 700), wait: 3, to: "\(dir)/screen-spotlight.png")
        d.boards.spotlight = nil
        await save(AlertsPage().padding(8), CGSize(width: 1100, height: 420), wait: 1, to: "\(dir)/screen-alerts.png")
        fflush(stdout)
    }

    /// The pictures of the dashboard and alerts in the documentation, taken from the real window.
    static func docs(_ dir: String) async {
        let d = Desk.shared, b = d.boards
        func snap(_ name: String) {
            guard let v = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 600 })?.contentView, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            v.cacheDisplay(in: v.bounds, to: r)
            try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
        }
        d.priceAlerts = [PriceAlert("NVDA", .above, 150, note: "above November's low"), PriceAlert("BTCUSD", .below, 45000), PriceAlert("TSLA", .downToday, 5, repeats: true)]
        d.page = .dashboard
        d.wantPrices()
        try? await Task.sleep(for: .seconds(6))
        snap("dashboard")
        if let w = b.board.widgets.first(where: { $0.kind == .quote }) {      // held halfway to its new place
            b.begin(w, .move, at: .zero)
            b.drag(to: CGPoint(x: -330, y: 190), cell: CGSize(width: 106, height: BoardGrid.row))
            try? await Task.sleep(for: .seconds(1))
            snap("dashboard-move")
            b.drag = nil
        }
        await save(Gallery(), CGSize(width: 930, height: 660), wait: 1, to: "\(dir)/gallery.png")
        b.open(.company)
        d.wantPrices()
        try? await Task.sleep(for: .seconds(8))
        snap("dashboard-company")
        d.page = .alerts
        try? await Task.sleep(for: .seconds(2))
        snap("alerts")
        if let x = b.all.last, b.all.count > 1 { b.delete(x.id) }
    }

    /// Every widget at its smallest, normal and a large size, side by side.
    static func widgets(_ dir: String, _ only: [String]) async {
        let col: CGFloat = 1290 / 12, row = BoardGrid.row
        for k in WidgetKind.allCases where only.isEmpty || only.contains(k.rawValue) {
            let i = k.info, sizes = [i.least, i.size, (w: max(i.size.w + 2, 7), h: i.size.h + 3)]
            let t = k == .fund ? "SPY" : k == .book || k == .trades ? "ETHUSD" : k == .dividends ? "KO" : "NVDA"
            let parts = sizes.map { s in (BoardWidget(k, link: nil, ticker: t), CGSize(width: CGFloat(s.w) * col - 8, height: CGFloat(s.h) * row - 8)) }
            let view = HStack(alignment: .top, spacing: 12) { ForEach(parts.indices, id: \.self) { n in WidgetFrame(w: parts[n].0).frame(width: parts[n].1.width, height: parts[n].1.height) } }.padding(10)
            let size = CGSize(width: parts.reduce(20 + 24) { $0 + $1.1.width }, height: parts.map(\.1.height).max()! + 20)
            await save(view, size, wait: 4, to: "\(dir)/widget-\(k.rawValue).png")
        }
    }
}

/// Developer aid: works the dashboard with made-up mouse events and prints what happened.
@MainActor enum BoardTests {
    static func run() async {
        let d = Desk.shared, b = d.boards
        d.page = .dashboard
        b.open(.overview)
        try? await Task.sleep(for: .seconds(1.5))
        guard let w = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 600 }), let view = w.contentView else {
            print("no window")
            return
        }
        NSApp.activate(ignoringOtherApps: true)      // a background app gets no drags: macOS spends the first click on activating it
        w.makeKeyAndOrderFront(nil)
        try? await Task.sleep(for: .seconds(0.8))
        guard NSApp.isActive else {
            print("  the app could not come to the front, so nothing was tested")
            return
        }
        let left: CGFloat = (d.prefs.sidebar ? 196 : 44) + 8, top: CGFloat = 40 + 26 + 8 + 24 + 8, bar = NSScroller.preferredScrollerStyle == .legacy ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0, wide = view.bounds.width - left - 8 - bar, col = (wide + 8) / 12, row = BoardGrid.row
        func say(_ name: String, _ ok: Bool, _ more: String = "") { print("  \(ok ? "ok   " : "FAIL ") \(name) \(more)"); fflush(stdout) }
        var number = 100
        func send(_ type: NSEvent.EventType, _ p: CGPoint, _ n: Int = 1) {
            let at = NSPoint(x: p.x, y: view.bounds.height - p.y)
            if type == .leftMouseDown { number += 1 }
            if let e = NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: number, clickCount: n, pressure: type == .leftMouseUp ? 0 : 1) { NSApp.postEvent(e, atStart: false) }
        }
        func drag(_ a: CGPoint, _ z: CGPoint, hold: Double = 0) async {
            send(.leftMouseDown, a)
            for i in 1...12 { let k = CGFloat(i) / 12; send(.leftMouseDragged, CGPoint(x: a.x + (z.x - a.x) * k, y: a.y + (z.y - a.y) * k)); try? await Task.sleep(for: .milliseconds(20)) }
            if hold > 0 { try? await Task.sleep(for: .seconds(hold)) }
            send(.leftMouseUp, z)
            try? await Task.sleep(for: .milliseconds(400))
        }
        func at(_ k: WidgetKind) -> GridRect { b.board.widgets.first { $0.kind == k }!.rect }
        func corner(_ r: GridRect) -> CGPoint { CGPoint(x: left + CGFloat(r.x) * col, y: top + CGFloat(r.y) * row) }
        func click(_ p: CGPoint) async { send(.leftMouseDown, p); send(.leftMouseUp, p); try? await Task.sleep(for: .milliseconds(400)) }

        let quote = at(.quote), q = corner(quote)
        await drag(CGPoint(x: q.x + 150, y: q.y + 12), CGPoint(x: q.x + 150 - 9 * col, y: q.y + 14))
        say("dragging a title moves the widget", at(.quote).x == 0 && at(.quote).y == 0, "\(quote) -> \(at(.quote)), watchlist now \(at(.watchlist))")
        b.undo()
        say("undo puts it back", at(.quote) == quote)
        try? await Task.sleep(for: .milliseconds(400))

        let watch = at(.watchlist), c = corner(watch)
        await drag(CGPoint(x: c.x + CGFloat(watch.w) * col - 13, y: c.y + CGFloat(watch.h) * row - 13), CGPoint(x: c.x + CGFloat(watch.w + 1) * col - 13, y: c.y + CGFloat(watch.h - 3) * row - 13))
        say("the corner resizes it", at(.watchlist).w == watch.w + 1 && at(.watchlist).h == watch.h - 3, "\(watch) -> \(at(.watchlist))")
        b.undo()
        try? await Task.sleep(for: .milliseconds(400))
        await drag(CGPoint(x: c.x + CGFloat(watch.w) * col - 10, y: c.y + 120), CGPoint(x: c.x + CGFloat(watch.w + 2) * col - 10, y: c.y + 190))
        say("the right edge changes only the width", at(.watchlist).w == watch.w + 2 && at(.watchlist).h == watch.h, "\(at(.watchlist))")
        b.undo()
        try? await Task.sleep(for: .milliseconds(400))

        await drag(CGPoint(x: c.x + 90, y: c.y + CGFloat(watch.h) * row - 6), CGPoint(x: c.x + 120, y: c.y + CGFloat(watch.h + 2) * row - 6))
        say("the bottom edge changes only the height", at(.watchlist).w == watch.w && at(.watchlist).h == watch.h + 2, "\(at(.watchlist))")
        b.undo()
        try? await Task.sleep(for: .milliseconds(400))

        await click(CGPoint(x: c.x + 60, y: c.y + 25 + 23 * 2 + 11))
        say("clicking a row changes the ticker everywhere", b.board.ticker(.gold) == "MSFT" && b.board.ticker(for: b.board.widgets.first { $0.kind == .chart }!) == "MSFT", b.board.ticker(.gold))

        b.edit { $0.locked = true }
        try? await Task.sleep(for: .milliseconds(300))
        await drag(CGPoint(x: q.x + 150, y: q.y + 12), CGPoint(x: q.x + 150 - 9 * col, y: q.y + 14))
        say("a locked layout does not move", at(.quote) == quote)
        b.edit { $0.locked = false }
        try? await Task.sleep(for: .milliseconds(300))

        await drag(CGPoint(x: q.x + 150, y: q.y + 12), CGPoint(x: q.x + 150, y: view.bounds.height - 14), hold: 2.5)
        say("holding at the bottom edge scrolls on", at(.quote).y > Int((view.bounds.height - top) / row), "\(quote) -> \(at(.quote))")
        b.undo()

        for (s, want) in [("ko", "KO"), ("btc", "BTCUSD")] { _ = d.command(s); say("typing \(s) selects it", b.board.ticker(.gold) == want && d.page == .dashboard, b.board.ticker(.gold)) }
        _ = d.command("NVDA OMON"); say("NVDA OMON shows the options chain", b.spotlight?.kind == .options && b.spotlight?.ticker == "NVDA")
        for k in WidgetKind.allCases where !Page.allCases.contains(where: { $0.code == k.info.code }) { b.spotlight = nil; _ = d.command(k.info.code); if b.spotlight?.kind != k { say("\(k.info.code) opens \(k.info.title)", false) } }
        _ = d.command("ECO"); say("ECO shows the calendar", b.spotlight?.kind == .economy)
        d.visit(.dashboard); say("the sidebar goes back", b.spotlight == nil)
        let was = d.priceAlerts.count
        say("NVDA ALRT 1 sets an alert", d.command("NVDA ALRT 1") == nil && d.priceAlerts.count == was + 1 && d.priceAlerts.last?.test == .below)
        say("nonsense is explained", d.command("NVDA ALRT soon") != nil && d.command("NVDA XYZ") != nil, d.command("NVDA XYZ") ?? "")
        d.priceAlerts.append(PriceAlert("BTCUSD", .above, 1))
        try? await Task.sleep(for: .seconds(7))
        say("a price alert goes off", d.alerts.first?.kind == Desk.priceAlert && d.priceAlerts.last?.armed == false, d.alerts.first?.text ?? "none")
        d.go(d.alerts.first?.page ?? ""); say("clicking it opens the chart", d.page == .chart && d.symbol == "BTCUSD", d.symbol)
        b.flush()
        let again = Boards(); say("the layout is saved", again.board == b.board && again.all.count == b.all.count)
    }
}
