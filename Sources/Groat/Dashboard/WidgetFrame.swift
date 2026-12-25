import GroatCore
import SwiftUI

/// The border, title bar and buttons around every widget.
struct WidgetFrame: View {
    @Environment(Desk.self) var d
    let w: BoardWidget
    var alone = false
    var act: (Boards.Drag.Act, (from: CGPoint, now: CGPoint)) -> Void = { _, _ in }
    var drop: () -> Void = {}
    @Local private var hover = false
    @Local private var asking = false
    @Local private var setting = false

    var body: some View {
        let b = d.boards.board, t = b.ticker(for: w), fixed = b.locked || alone
        VStack(spacing: 0) {
            header(t, fixed)
            WidgetBody(w: w, t: t).equatable().environment(\.bare, true)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).clipped()
        }
        .background(T.panel)
        .overlay(Rectangle().strokeBorder(d.boards.drag?.id == w.id ? T.gold : T.line, lineWidth: 1).allowsHitTesting(false))
        .overlay { if !fixed { edges } }
        .onHover { hover = $0 }
        .accessibilityElement(children: .contain).accessibilityLabel(w.kind.info.title)
    }

    var follows: Bool { w.kind.info.shows != nil && !(w.kind == .news && w.choices.topic != nil) }

    func header(_ t: String, _ fixed: Bool) -> some View {
        HStack(spacing: 7) {
            if w.kind.usesColour { swatch }
            if follows {
                Button { asking = true } label: {
                    HStack(spacing: 3) { Text(t).foregroundStyle(T.gold); Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).foregroundStyle(T.dim) }
                }
                .buttonStyle(.plain).layoutPriority(2).help("Change the ticker").accessibilityLabel("\(t), change the ticker")
                .popover(isPresented: $asking, arrowEdge: .bottom) {
                    TickerSearch { d.boards.set($0, for: w); d.wantPrices(); asking = false }.environment(d)
                }
            }
            HStack(spacing: 0) {
                Text(title.uppercased()).foregroundStyle(T.white).lineLimit(1).truncationMode(.tail).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .pointerStyle(fixed ? .default : .grabIdle)
            .gesture(drag(.move), isEnabled: !fixed)
            .onTapGesture(count: 2) { expand() }
            if hover || setting { buttons(fixed) }
        }
        .font(T.mono(11.5, .semibold)).padding(.horizontal, 8).frame(height: 25).background(T.head)
        .contextMenu { menu(fixed) }
    }
    var title: String { w.kind == .news ? (w.choices.topic.map { "\($0) news" } ?? "News") : w.kind.info.title }

    /// The colour a widget follows. Click to change it.
    var swatch: some View {
        Menu {
            ForEach(Channel.allCases, id: \.self) { c in Button(w.link == c ? "✓ \(c.name)" : c.name) { var n = w; n.link = c; d.boards.update(n) } }
            Button(w.link == nil ? "✓ On its own" : "On its own") {
                var n = w
                n.ticker = d.boards.board.ticker(for: w)
                n.link = nil
                d.boards.update(n)
            }
        } label: {
            Rectangle().fill(w.link?.color ?? .clear).overlay(Rectangle().strokeBorder(w.link?.color ?? T.dim, lineWidth: 1)).frame(width: 9, height: 9).padding(3).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help(w.link.map { "Shares its ticker with the other \($0.rawValue) widgets" } ?? "On its own: shares its ticker with nothing")
        .accessibilityLabel("Colour group: \(w.link?.name ?? "none")")
    }

    func buttons(_ fixed: Bool) -> some View {
        HStack(spacing: 9) {
            if follows { icon("bell", "Set a price alert") { d.alertFor = d.boards.board.ticker(for: w) } }
            if WidgetSettings.has(w.kind) {
                icon("slider.horizontal.3", "Settings") { setting = true }
                    .popover(isPresented: $setting, arrowEdge: .bottom) { WidgetSettings(w: w).environment(d) }
            }
            if !alone { icon("arrow.up.left.and.arrow.down.right", "Show on the whole page") { expand() } }
            if !fixed { icon("xmark", "Remove") { withAnimation(.snappy(duration: 0.18)) { d.boards.remove(w.id) } } }
        }
    }
    func icon(_ n: String, _ help: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Image(systemName: n).font(.system(size: 10, weight: .semibold)).foregroundStyle(T.dim).frame(width: 13, height: 16).contentShape(Rectangle()) }
            .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
    @ViewBuilder func menu(_ fixed: Bool) -> some View {
        let t = d.boards.board.ticker(for: w)
        if follows {
            Button("Open chart of \(t)") { d.open(t) }
            Button("Set a price alert…") { d.alertFor = t }
            Divider()
        }
        Button("Show on the whole page") { expand() }.disabled(alone)
        Button("Duplicate") { d.boards.duplicate(w) }.disabled(fixed)
        Button("Remove") { d.boards.remove(w.id) }.disabled(fixed)
    }
    func expand() { if !alone { d.boards.spotlight = w } }

    // MARK: Moving and resizing
    func drag(_ a: Boards.Drag.Act) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("board"))
            .onChanged { act(a, ($0.startLocation, $0.location)) }
            .onEnded { _ in drop() }
    }
    var edges: some View {
        ZStack(alignment: .bottomTrailing) {
            Color.clear.allowsHitTesting(false)
            // the edges reach a little into the gap between widgets, so they are easy to grab
            HStack(spacing: 0) { Spacer(); grip(.width, .trailing).frame(width: 9).offset(x: 4) }.padding(.top, 25)
            VStack(spacing: 0) { Spacer(); grip(.height, .bottom).frame(height: 9).offset(y: 4) }
            Path { p in
                for k in [4.0, 8.0] { p.move(to: CGPoint(x: 13, y: 13 - k)); p.addLine(to: CGPoint(x: 13 - k, y: 13)) }
            }
            .stroke(T.dim.opacity(hover ? 0.9 : 0), lineWidth: 1).frame(width: 15, height: 15)
            .contentShape(Rectangle()).pointerStyle(.frameResize(position: .bottomTrailing)).gesture(drag(.both))
        }
    }
    func grip(_ a: Boards.Drag.Act, _ side: FrameResizePosition) -> some View {
        Color.clear.contentShape(Rectangle()).pointerStyle(.frameResize(position: side)).gesture(drag(a))
    }
}

/// Finds a ticker by symbol or name: US stocks at once, everything else through Yahoo.
struct TickerSearch: View {
    var hint = "Ticker or name", width: CGFloat = 330
    let choose: (String) -> Void
    @Local private var text = ""
    @Local private var found: [Found] = []
    @FocusState private var on: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField(hint, text: $text).textFieldStyle(.plain).font(T.mono(13)).padding(.horizontal, 9).frame(height: 30)
                .background(T.field).focused($on).onSubmit { submit() }
            ForEach(found.prefix(9)) { f in
                Button { choose(f.ticker) } label: {
                    HStack(spacing: 8) {
                        Text(f.ticker).foregroundStyle(T.gold).frame(width: 96, alignment: .leading)
                        Text(f.name).foregroundStyle(T.white).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(f.type).foregroundStyle(T.dim)
                    }
                    .font(T.mono(11.5)).padding(.horizontal, 9).frame(height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(width: width).background(T.panel).onAppear { on = true }
        .task(id: text) { await search() }
    }
    var typed: String { text.trimmingCharacters(in: .whitespaces) }

    func search() async {
        let q = typed.uppercased()
        guard !q.isEmpty else { found = []; return }
        let own = (Markets.indices + Markets.crypto + Markets.macro).filter { $0.ticker.hasPrefix(q) || $0.name.uppercased().hasPrefix(q) }.map { Found(ticker: $0.ticker, name: $0.name, type: "") }
        let stocks = Screener.universe.lazy.filter { $0.s.hasPrefix(q) || (q.count > 2 && $0.name.uppercased().contains(q)) }.prefix(6).map { Found(ticker: $0.s, name: $0.name, type: "Equity") }
        let local = (own + stocks).sorted { ($0.ticker == q ? 0 : 1) < ($1.ticker == q ? 0 : 1) }
        found = local
        try? await Task.sleep(for: .milliseconds(280))
        guard !Task.isCancelled, let more = try? await Yahoo.shared.find(q), !Task.isCancelled else { return }
        found = local + more.filter { m in !local.contains { $0.ticker == m.ticker } }
    }
    /// Return takes the ticker as typed when it is one, and otherwise the first match.
    func submit() {
        let q = typed
        guard !q.isEmpty else { return }
        let t = Markets.ticker(q)
        if Screener.universe.contains(where: { $0.s == t }) || Markets.asset(t) != .stock {
            choose(t)
            return
        }
        Task {
            let r = (try? await Yahoo.shared.find(q)) ?? []
            if r.contains(where: { $0.ticker == t }) { choose(t) } else if let f = found.first ?? r.first { choose(f.ticker) } else { choose(t) }
        }
    }
}

/// Choices for one widget.
struct WidgetSettings: View {
    @Environment(Desk.self) var d
    let w: BoardWidget
    static func has(_ k: WidgetKind) -> Bool { [.chart, .news, .watchlist, .compare, .correlation, .movers, .economy, .results].contains(k) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch w.kind {
            case .chart:
                choice("Draw as", [("candles", "Candles"), ("line", "Line")], w.choices.style ?? "candles") { v in set { $0.style = v } }
                choice("Lower pane", ["Volume", "RSI", "MACD", "None"].map { ($0, $0) }, w.choices.lower ?? "Volume") { v in set { $0.lower = v } }
                heading("Averages, in days")
                HStack(spacing: 4) { ForEach([10, 20, 50, 100, 200], id: \.self) { average($0) } }
            case .news:
                choice("Show", [("", "The ticker"), ("All", "All"), ("Equities", "Stocks"), ("Macro", "Macro"), ("Commodities", "Goods"), ("Crypto", "Crypto")], w.choices.topic ?? "") { v in set { $0.topic = v.isEmpty ? nil : v } }
            case .movers:
                choice("Stocks", [("", "Over $2B"), ("sp", "S&P 500"), ("all", "Any size")], w.choices.sort ?? "") { v in set { $0.sort = v.isEmpty ? nil : v } }
            case .economy:
                choice("Importance", [("", "All"), ("2", "Medium and high"), ("3", "High")], w.choices.sort ?? "") { v in set { $0.sort = v.isEmpty ? nil : v } }
                choice("Country", [("", "All"), ("USD", "US only")], w.choices.side ?? "") { v in set { $0.side = v.isEmpty ? nil : v } }
            case .results:
                choice("Companies worth", [("", "Over $2B"), ("10", "Over $10B"), ("0", "Any size")], w.choices.sort ?? "") { v in set { $0.sort = v.isEmpty ? nil : v } }
            default: tickers
            }
        }
        .padding(12).frame(width: 356, alignment: .leading).background(T.panel)
    }
    private func set(_ f: (inout BoardWidget.Choices) -> Void) { d.boards.change(w, f) }
    private func heading(_ s: String) -> some View { Text(s).font(T.mono(10.5)).foregroundStyle(T.dim) }
    private func choice(_ name: String, _ items: [(String, String)], _ now: String, _ f: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            heading(name)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 4, alignment: .leading)], alignment: .leading, spacing: 4) {
                ForEach(items, id: \.0) { v, n in Button(n) { f(v) }.buttonStyle(GroatButton(on: v == now)).fixedSize() }
            }
        }
    }
    private func average(_ n: Int) -> some View {
        let on = (w.choices.averages ?? [50, 200]).contains(n)
        return Button("\(n)") { set { c in let a = c.averages ?? [50, 200]; c.averages = on ? a.filter { $0 != n } : (a + [n]).sorted() } }.buttonStyle(GroatButton(on: on))
    }
    /// The list itself: remove, reorder, add.
    @ViewBuilder private var tickers: some View {
        let list = w.choices.tickers ?? w.kind.starters
        heading("Tickers, in order")
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element) { i, t in
                    HStack(spacing: 10) {
                        Text(t).foregroundStyle(T.white).frame(width: 90, alignment: .leading)
                        Text(d.quotes[t]?.name ?? "").foregroundStyle(T.dim).lineLimit(1)
                        Spacer(minLength: 4)
                        small("chevron.up", "Move \(t) up") { set { c in var l = list; l.swapAt(i, i - 1); c.tickers = l } }.disabled(i == 0)
                        small("chevron.down", "Move \(t) down") { set { c in var l = list; l.swapAt(i, i + 1); c.tickers = l } }.disabled(i == list.count - 1)
                        small("xmark", "Remove \(t)") { set { $0.tickers = list.filter { $0 != t } } }
                    }
                    .font(T.mono(11.5)).frame(height: 22)
                }
            }
        }
        .frame(height: min(CGFloat(list.count) * 22, 240))
        TickerSearch(hint: "Add a ticker or name") { t in
            if !list.contains(t), list.count < 60 { set { $0.tickers = list + [t] }; d.wantPrices() }
        }
    }
    private func small(_ n: String, _ label: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Image(systemName: n).font(.system(size: 9, weight: .bold)).foregroundStyle(T.dim).frame(width: 14, height: 18).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(label)
    }
}
