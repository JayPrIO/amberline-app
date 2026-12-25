import Foundation

/// A place on the dashboard's grid: 12 columns wide, as many rows as needed.
public struct GridRect: Codable, Equatable, Sendable {
    public var x, y, w, h: Int
    public init(_ x: Int, _ y: Int, _ w: Int, _ h: Int) { self.x = x; self.y = y; self.w = w; self.h = h }

    public var bottom: Int { y + h }
    var middle: Double { Double(y) + Double(h) / 2 }
    func sharesColumns(with r: GridRect) -> Bool { x < r.x + r.w && r.x < x + w }
    public func overlaps(_ r: GridRect) -> Bool { sharesColumns(with: r) && y < r.bottom && r.y < bottom }
}

/// Anything that sits on the grid.
public protocol Tiled: Identifiable, Sendable where ID == UUID {
    var rect: GridRect { get set }
    /// The smallest useful size, in columns and rows.
    var least: (w: Int, h: Int) { get }
}

/// Moves and resizes tiles. Tiles never overlap, never leave the grid, and always float up into free space.
/// Every function starts from a settled layout and returns a settled one, so a drag can be previewed by calling it again and again.
public enum TileGrid {
    public static let columns = 12, tallest = 40

    static func fitted<T: Tiled>(_ t: T) -> T {
        var t = t
        t.rect.w = min(max(t.rect.w, t.least.w), columns)
        t.rect.h = min(max(t.rect.h, t.least.h), tallest)
        t.rect.x = min(max(t.rect.x, 0), columns - t.rect.w)
        t.rect.y = max(t.rect.y, 0)
        return t
    }

    /// Settles tiles in the order given: each goes as high as the ones before it allow.
    static func stack<T: Tiled>(_ items: [T]) -> [T] {
        var done: [T] = []
        for item in items {
            var t = fitted(item)
            t.rect.y = done.filter { $0.rect.sharesColumns(with: t.rect) }.map(\.rect.bottom).filter { $0 <= t.rect.y }.max() ?? 0
            while let hit = done.first(where: { $0.rect.overlaps(t.rect) }) { t.rect.y = hit.rect.bottom }
            done.append(t)
        }
        return done
    }

    static func reading<T: Tiled>(_ items: [T]) -> [T] {
        items.sorted { ($0.rect.y, $0.rect.x, $0.id.uuidString) < ($1.rect.y, $1.rect.x, $1.id.uuidString) }
    }

    /// Closes gaps and removes overlaps, keeping the order.
    public static func settle<T: Tiled>(_ items: [T]) -> [T] { restore(stack(reading(items)), like: items) }

    /// Puts a tile at a new place. Others make way once it is dragged past their middle.
    public static func move<T: Tiled>(_ items: [T], _ id: UUID, x: Int, y: Int) -> [T] {
        guard var moving = items.first(where: { $0.id == id }) else { return items }
        let from = moving.rect; moving.rect.x = x; moving.rect.y = y; moving = fitted(moving)
        let others = reading(items.filter { $0.id != id }), to = moving.rect
        let above = others.filter { other in
            guard other.rect.sharesColumns(with: to) else { return other.rect.y < to.y }
            let wasAbove = from.sharesColumns(with: other.rect) ? other.rect.y < from.y : other.rect.middle < Double(to.y)
            return wasAbove ? other.rect.middle < Double(to.y) : other.rect.middle < Double(to.bottom) && to.y > from.y
        }
        let ids = Set(above.map(\.id))
        return restore(stack(above + [moving] + others.filter { !ids.contains($0.id) }), like: items)
    }

    /// Changes a tile's size from its bottom right corner. Tiles in the way move down.
    public static func resize<T: Tiled>(_ items: [T], _ id: UUID, w: Int, h: Int) -> [T] {
        guard var changing = items.first(where: { $0.id == id }) else { return items }
        changing.rect.w = min(w, columns - changing.rect.x); changing.rect.h = h; changing = fitted(changing)
        let others = reading(items.filter { $0.id != id }), y = changing.rect.y
        return restore(stack(others.filter { $0.rect.y < y } + [changing] + others.filter { $0.rect.y >= y }), like: items)
    }

    /// The first free spot for a new tile, reading left to right and down.
    public static func spot<T: Tiled>(in items: [T], w: Int, h: Int) -> GridRect {
        let end = items.map(\.rect.bottom).max() ?? 0
        for y in 0...end {
            for x in 0...max(columns - w, 0) {
                let r = GridRect(x, y, w, h)
                if !items.contains(where: { $0.rect.overlaps(r) }) { return r }
            }
        }
        return GridRect(0, end, w, h)
    }

    /// Same tiles in the original order, so the views keep their identity.
    private static func restore<T: Tiled>(_ settled: [T], like items: [T]) -> [T] {
        let by = Dictionary(settled.map { ($0.id, $0) }) { a, _ in a }
        return items.compactMap { by[$0.id] }
    }
}
