import GroatCore
import SwiftUI

/// A string that can open a sheet.
struct Named: Identifiable { let id: String }

/// The user's dashboards: what is on them, where, and which ticker each colour shows.
@MainActor @Observable final class Boards {
    private struct Saved: Codable { var boards: [Dashboard], current: UUID? }

    /// A widget being moved or resized, and the layout that would result.
    struct Drag {
        enum Act { case move, width, height, both }
        let id: UUID, act: Act, base: [BoardWidget], from: CGPoint
        var by = CGSize.zero, layout: [BoardWidget]
    }

    private(set) var all: [Dashboard]
    private(set) var current: UUID
    /// One widget shown on the whole page.
    var spotlight: BoardWidget?
    var drag: Drag?
    var gallery = false
    private(set) var past: [[Dashboard]] = []
    @ObservationIgnored private var saving: Task<Void, Never>?
    private static let file = "dashboards.json"

    init() {
        let saved = Paths.load(Saved.self, Self.file), boards = saved?.boards ?? []
        if saved == nil, let old = try? Data(contentsOf: Paths.file(Self.file)) {      // unreadable: start fresh, but keep what was there
            try? old.write(to: Paths.file("dashboards-unreadable.json"))
        }
        let list = boards.isEmpty ? [Template.overview.make()] : boards
        all = list
        current = list.first { $0.id == saved?.current }?.id ?? list[0].id
    }

    var board: Dashboard { all.first { $0.id == current } ?? all[0] }

    /// Tickers that what is shown needs prices for.
    var wanted: Set<String> {
        guard let s = spotlight else { return board.wanted }
        var all = board.wanted
        if s.kind.info.shows != nil { all.insert(board.ticker(for: s)) }
        return all.union(s.choices.tickers ?? s.kind.starters)
    }
    func shows(_ k: WidgetKind) -> Bool { spotlight?.kind == k || board.widgets.contains { $0.kind == k } }

    // MARK: Changing things
    private func remember() { past.append(all); if past.count > 30 { past.removeFirst() } }
    func undo() {
        guard let last = past.popLast() else { return }
        all = last.map { old in old.keeping(all.first { $0.id == old.id }) }
        if !all.contains(where: { $0.id == current }) { current = all[0].id }
        save()
    }

    /// Changes the dashboard that is showing. Layout changes can be undone; picking a ticker is not worth an undo step.
    func edit(undoable: Bool = true, _ change: (inout Dashboard) -> Void) {
        guard let i = all.firstIndex(where: { $0.id == current }) else { return }
        var next = all[i]
        change(&next)
        guard next != all[i] else { return }
        if undoable { remember() }
        all[i] = next
        save()
    }
    func update(_ w: BoardWidget, undoable: Bool = false) {
        if spotlight?.id == w.id { spotlight = w }
        edit(undoable: undoable) { b in if let i = b.widgets.firstIndex(where: { $0.id == w.id }) { b.widgets[i] = w } }
    }
    func change(_ w: BoardWidget, _ f: (inout BoardWidget.Choices) -> Void) { var n = w; f(&n.choices); update(n) }
    func pick(_ ticker: String, _ c: Channel) { edit(undoable: false) { $0.tickers[c.rawValue] = ticker } }
    /// Changes what a widget shows: for everything with its colour, or for itself alone.
    func set(_ ticker: String, for w: BoardWidget) {
        if let c = w.link { pick(ticker, c) } else { var n = w; n.ticker = ticker; update(n) }
    }
    func add(_ k: WidgetKind) { edit { _ = $0.add(k) } }
    func remove(_ id: UUID) { edit { b in b.widgets = TileGrid.settle(b.widgets.filter { $0.id != id }) } }
    func duplicate(_ w: BoardWidget) {
        edit { b in
            var copy = w
            copy.id = UUID()
            copy.rect = TileGrid.spot(in: b.widgets, w: w.rect.w, h: w.rect.h)
            b.widgets = TileGrid.settle(b.widgets + [copy])
        }
    }

    // MARK: Dashboards
    func select(_ id: UUID) { current = id; spotlight = nil; save() }
    func open(_ t: Template) {
        remember()
        var b = t.make(), n = 2
        let plain = b.name
        while all.contains(where: { $0.name == b.name }) { b.name = "\(plain) \(n)"; n += 1 }
        all.append(b)
        select(b.id)
    }
    func copy(_ id: UUID) {
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        remember()
        var b = all[i]
        b.id = UUID()
        b.name += " copy"
        for k in b.widgets.indices { b.widgets[k].id = UUID() }
        all.insert(b, at: i + 1)
        select(b.id)
    }
    func rename(_ id: UUID, _ name: String) {
        let n = String(name.trimmingCharacters(in: .whitespaces).prefix(40))
        guard !n.isEmpty, let i = all.firstIndex(where: { $0.id == id }) else { return }
        all[i].name = n
        save()
    }
    func delete(_ id: UUID) {
        guard all.count > 1, let i = all.firstIndex(where: { $0.id == id }) else { return }
        remember()
        all.remove(at: i)
        if current == id { current = all[min(i, all.count - 1)].id }
        save()
    }
    /// Shows one widget on its own, without adding it.
    func show(_ k: WidgetKind, _ ticker: String?) { spotlight = BoardWidget(k, link: ticker == nil ? .gold : nil, ticker: ticker) }

    // MARK: Dragging
    func begin(_ w: BoardWidget, _ act: Drag.Act, at p: CGPoint) {
        guard drag == nil, !board.locked else { return }
        drag = Drag(id: w.id, act: act, base: board.widgets, from: p, layout: board.widgets)
    }
    /// `p` is where the pointer is on the board, which keeps growing while it scrolls.
    func drag(to p: CGPoint, cell: CGSize) {
        guard var g = drag, let w = g.base.first(where: { $0.id == g.id }) else { return }
        g.by = CGSize(width: p.x - g.from.x, height: p.y - g.from.y)
        let dx = Int((g.by.width / cell.width).rounded()), dy = Int((g.by.height / cell.height).rounded())
        switch g.act {
        case .move: g.layout = TileGrid.move(g.base, g.id, x: w.rect.x + dx, y: w.rect.y + dy)
        case .width: g.layout = TileGrid.resize(g.base, g.id, w: w.rect.w + dx, h: w.rect.h)
        case .height: g.layout = TileGrid.resize(g.base, g.id, w: w.rect.w, h: w.rect.h + dy)
        case .both: g.layout = TileGrid.resize(g.base, g.id, w: w.rect.w + dx, h: w.rect.h + dy)
        }
        drag = g
    }
    func drop() {
        guard let g = drag else { return }
        edit { $0.widgets = g.layout }
        drag = nil
    }

    // MARK: Saving
    private func save() {
        saving?.cancel()
        saving = Task { try? await Task.sleep(for: .seconds(0.5)); if !Task.isCancelled { flush() } }
    }
    func flush() { Paths.save(Saved(boards: all, current: current), Self.file) }
}
