import GroatCore
import SwiftUI

extension Channel {
    var color: Color { switch self { case .gold: T.gold; case .blue: Color(0x5B9BF5); case .green: Color(0x6CCB68) } }
    var name: String { rawValue.capitalized }
}

struct DashboardPage: View {
    @Environment(Desk.self) var d
    var body: some View {
        @Bindable var boards = d.boards
        VStack(spacing: 8) {
            if let w = d.boards.spotlight {
                Spotlight(w: w)
            } else {
                BoardBar().zIndex(1)
                BoardGrid(board: d.boards.board)
            }
        }
        .onAppear { d.wantPrices() }
        .onChange(of: d.boards.current) { d.wantPrices() }
        .sheet(isPresented: $boards.gallery) { Gallery().environment(d) }
    }
}

/// One widget on the whole page, from the command line or a widget's own button.
struct Spotlight: View {
    @Environment(Desk.self) var d
    let w: BoardWidget
    var body: some View {
        let kept = d.boards.board.widgets.contains { $0.id == w.id }
        HStack(spacing: 8) {
            Button("‹ Dashboard") { d.boards.spotlight = nil }.buttonStyle(GroatButton()).keyboardShortcut(.cancelAction)
            Text(w.kind.info.about).font(T.mono(11)).foregroundStyle(T.dim).lineLimit(1)
            Spacer()
            if !kept {
                Button("Add to dashboard") {
                    d.boards.edit { b in
                        var n = w
                        n.rect = TileGrid.spot(in: b.widgets, w: w.rect.w, h: w.rect.h)
                        b.widgets = TileGrid.settle(b.widgets + [n])
                    }
                    d.boards.spotlight = nil
                }.buttonStyle(GroatButton(on: true))
            }
        }
        WidgetFrame(w: w, alone: true)
    }
}

/// Dashboard tabs, the ticker each colour shows, and the buttons that change the layout.
struct BoardBar: View {
    @Environment(Desk.self) var d
    @Local private var renaming: UUID?
    @Local private var name = ""
    @Local private var deleting: Dashboard?

    var body: some View {
        let b = d.boards.board
        HStack(spacing: 6) {
            ViewThatFits(in: .horizontal) {
                tabs(b)
                ScrollView(.horizontal) { tabs(b) }.scrollIndicators(.never)
            }
            Menu {
                ForEach(Template.allCases) { t in Button("\(t.rawValue): \(t.about)") { d.boards.open(t) } }
            } label: { Image(systemName: "plus") }
                .menuStyle(.button).buttonStyle(GroatButton()).menuIndicator(.hidden).fixedSize()
                .help("New dashboard").accessibilityLabel("New dashboard")
            Spacer(minLength: 8)
            ForEach(b.links, id: \.self) { ChannelBox(channel: $0) }
            Button { d.boards.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .buttonStyle(GroatButton()).disabled(d.boards.past.isEmpty).help("Undo the last change").accessibilityLabel("Undo")
            Button { d.boards.edit { $0.locked.toggle() } } label: { Image(systemName: b.locked ? "lock.fill" : "lock.open") }
                .buttonStyle(GroatButton(on: b.locked)).help(b.locked ? "Unlock the layout" : "Lock the layout")
                .accessibilityLabel(b.locked ? "Unlock the layout" : "Lock the layout")
            Button("Add widget") { d.boards.gallery = true }.buttonStyle(GroatButton(on: true)).disabled(b.locked)
        }
        .frame(height: 24)
        .alert("Rename dashboard", isPresented: Binding { renaming != nil } set: { if !$0 { renaming = nil } }) {
            TextField("Name", text: $name)
            Button("Rename") { if let r = renaming { d.boards.rename(r, name) } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete \(deleting?.name ?? "")?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }) {
            Button("Delete", role: .destructive) { if let x = deleting { d.boards.delete(x.id) } }
        } message: { Text("Undo brings it back until you quit.") }
    }

    func tabs(_ b: Dashboard) -> some View { HStack(spacing: 4) { ForEach(d.boards.all) { tab($0, on: $0.id == b.id) } } }
    func tab(_ x: Dashboard, on: Bool) -> some View {
        Button(x.name) { d.boards.select(x.id) }
            .buttonStyle(GroatButton(on: on)).lineLimit(1).fixedSize()
            .contextMenu {
                Button("Rename…") { name = x.name; renaming = x.id }
                Button("Duplicate") { d.boards.copy(x.id) }
                Button("Delete…") { deleting = x }.disabled(d.boards.all.count < 2)
            }
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The ticker that every widget of one colour shows.
struct ChannelBox: View {
    @Environment(Desk.self) var d
    let channel: Channel
    @Local private var open = false
    var body: some View {
        let t = d.boards.board.ticker(channel)
        Button { open = true } label: {
            HStack(spacing: 6) {
                Rectangle().fill(channel.color).frame(width: 8, height: 8)
                Text(t).fontWeight(.semibold)
                if let q = d.quotes[t] { Text(Fmt.pct(q.pct / 100, 2)).foregroundStyle(T.sign(q.pct)) }
            }
        }
        .buttonStyle(GroatButton()).fixedSize()
        .help("Ticker shown by \(channel.rawValue) widgets")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            TickerSearch { d.boards.pick($0, channel); d.wantPrices(); open = false }.environment(d)
        }
    }
}

/// The widgets, on 12 columns that stretch with the window.
struct BoardGrid: View {
    @Environment(Desk.self) var d
    let board: Dashboard
    static let row: CGFloat = 34, gap: CGFloat = 8
    @Local private var scroll = ScrollPosition()
    @Local private var top: CGFloat = 0
    @Local private var pointer: CGPoint?
    /// Room for widgets, without the scroll bar that some Macs always show.
    @Local private var width: CGFloat = 0

    var body: some View {
        GeometryReader { g in
            let cell = CGSize(width: ((width > 0 ? width : g.size.width) + Self.gap) / CGFloat(TileGrid.columns), height: Self.row)
            let drag = d.boards.drag, tiles = drag?.layout ?? board.widgets
            let rows = tiles.map(\.rect.bottom).max() ?? 0
            ScrollView {
                ZStack(alignment: .topLeading) {
                    Color.clear.frame(height: max(CGFloat(rows) * Self.row + (drag == nil ? 0 : g.size.height / 2), g.size.height - 1))
                        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
                    if let drag, let w = tiles.first(where: { $0.id == drag.id }) { shadow(frame(w.rect, cell)) }
                    ForEach(tiles) { w in tile(w, cell, drag, g.size.height) }
                    if board.widgets.isEmpty { empty.frame(width: g.size.width, height: g.size.height * 0.8) }
                }
            }
            .scrollIndicators(.automatic)
            .scrollPosition($scroll)
            .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { _, y in
                top = y
                if let p = pointer { d.boards.drag(to: CGPoint(x: p.x, y: p.y + y), cell: cell) }
            }
            .coordinateSpace(.named("board"))
            .task(id: drag == nil) { await glide(g.size.height) }
        }
        .clipped()
    }

    func frame(_ r: GridRect, _ c: CGSize) -> CGRect {
        CGRect(x: CGFloat(r.x) * c.width, y: CGFloat(r.y) * c.height, width: CGFloat(r.w) * c.width - Self.gap, height: CGFloat(r.h) * c.height - Self.gap)
    }
    func shadow(_ f: CGRect) -> some View {
        Rectangle().fill(T.gold.opacity(0.1)).overlay(Rectangle().strokeBorder(T.gold.opacity(0.6), style: .init(lineWidth: 1, dash: [5, 4])))
            .frame(width: f.width, height: f.height).offset(x: f.minX, y: f.minY)
            .animation(.snappy(duration: 0.15), value: f)
    }
    @ViewBuilder func tile(_ w: BoardWidget, _ c: CGSize, _ drag: Boards.Drag?, _ height: CGFloat) -> some View {
        let mine = drag?.id == w.id, f = mine ? held(w, c, drag!) : frame(w.rect, c)
        WidgetFrame(w: w, act: { a, p in follow(w, a, p, c) }, drop: { pointer = nil; withAnimation(.snappy(duration: 0.18)) { d.boards.drop() } })
            .frame(width: f.width, height: f.height)
            .shadow(color: .black.opacity(mine ? 0.8 : 0), radius: 14)
            .offset(x: f.minX, y: f.minY)
            .zIndex(mine ? 2 : 0)
            .animation(mine ? nil : .snappy(duration: 0.18), value: f)
    }
    /// Where a held tile is drawn: right under the pointer, while its shadow snaps to the grid.
    func held(_ w: BoardWidget, _ c: CGSize, _ g: Boards.Drag) -> CGRect {
        guard let b = g.base.first(where: { $0.id == w.id }) else { return frame(w.rect, c) }
        var f = frame(b.rect, c)
        let least = frame(GridRect(0, 0, w.least.w, w.least.h), c)
        if g.act == .move { f.origin.x += g.by.width; f.origin.y += g.by.height }
        if g.act == .width || g.act == .both { f.size.width = min(max(f.width + g.by.width, least.width), CGFloat(TileGrid.columns) * c.width - Self.gap - f.minX) }
        if g.act == .height || g.act == .both { f.size.height = max(f.height + g.by.height, least.height) }
        return f
    }
    /// `p.from` and `p.now` are in the visible area; adding the scroll offset gives the place on the board.
    func follow(_ w: BoardWidget, _ a: Boards.Drag.Act, _ p: (from: CGPoint, now: CGPoint), _ c: CGSize) {
        if d.boards.drag == nil { d.boards.begin(w, a, at: CGPoint(x: p.from.x, y: p.from.y + top)) }
        pointer = p.now
        d.boards.drag(to: CGPoint(x: p.now.x, y: p.now.y + top), cell: c)
    }
    /// Scrolls while a tile is held near the top or bottom edge.
    func glide(_ height: CGFloat) async {
        while !Task.isCancelled, d.boards.drag != nil {
            if let p = pointer {
                let edge: CGFloat = 46, push = p.y > height - edge ? p.y - height + edge : p.y < edge ? p.y - edge : 0
                if push != 0 { scroll.scrollTo(y: max(top + push * 0.35, 0)) }
            }
            try? await Task.sleep(for: .milliseconds(16))
        }
    }
    var empty: some View {
        VStack(spacing: 14) {
            Text("This dashboard is empty.").font(T.mono(15, .semibold)).foregroundStyle(T.white)
            Text("Add widgets, then drag them by their title and resize them from their edges.").font(T.mono(12)).foregroundStyle(T.dim)
            Button("Add widget") { d.boards.gallery = true }.buttonStyle(GroatButton(on: true, big: true))
        }
    }
}
