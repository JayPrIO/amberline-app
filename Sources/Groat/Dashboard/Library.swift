import GroatCore
import SwiftUI

/// One piece of downloaded data. Every widget that needs it shares it, so ten widgets on NVDA ask once.
@MainActor @Observable final class Slot<V> {
    private(set) var value: V?
    private(set) var error: String?
    private(set) var at = 0.0
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored fileprivate var used = Date().timeIntervalSince1970
    @ObservationIgnored private var fails = 0
    /// Seconds to wait after a failure: 15, then twice as long each time, up to a quarter of an hour.
    var pause: Double { min(15 * pow(2, Double(min(fails, 7) - 1)), 900) }

    /// Loads it if it is missing or older than `age` seconds. A failure keeps the old value.
    func refresh(_ age: Double, _ load: @escaping @MainActor () async throws -> V) async {
        used = Date().timeIntervalSince1970
        if let job {
            await job.value
            return
        }
        if value != nil, used - at < age { return }
        let t = Task { [weak self] in
            do { let v = try await load(); self?.took(v) } catch { self?.missed(error) }
        }
        job = t
        await t.value
        job = nil
    }
    private func took(_ v: V) { value = v; error = nil; fails = 0; at = Date().timeIntervalSince1970 }
    private func missed(_ e: Error) { fails += 1; let text = e.localizedDescription; if error != text { error = text } }
}

@MainActor final class Library {
    private var slots: [String: AnyObject] = [:]

    func slot<V>(_ key: String) -> Slot<V> {
        if let s = slots[key] as? Slot<V> { return s }
        let s = Slot<V>()
        slots[key] = s
        return s
    }
    func sweep<V>(_ type: V.Type, prefix: String) {
        let old = Date().timeIntervalSince1970 - 1800
        for (k, s) in slots where k.hasPrefix(prefix) { if let s = s as? Slot<V>, s.used < old { slots[k] = nil } }
    }

    /// Eleven years of daily prices, shared by every widget that does sums on them.
    func history(_ ticker: String) async throws -> [Candle] {
        let s: Slot<[Candle]> = slot("history:" + ticker)
        sweep([Candle].self, prefix: "history:")
        await s.refresh(1800) {
            let from = Int(Date().timeIntervalSince1970) - 11 * 365 * 86400
            return try await Yahoo.shared.daily(Markets.feed(ticker), from: from, repair: Markets.asset(ticker) != .crypto).candles
        }
        guard let v = s.value else { throw FeedError("No prices were found for \(ticker)") }
        return v
    }
    /// Histories for several tickers, in the order given. Ones that fail are left out.
    func histories(_ tickers: [String]) async -> [(ticker: String, candles: [Candle])] {
        var out: [String: [Candle]] = [:]
        await withTaskGroup(of: (String, [Candle]?).self) { g in
            for t in tickers { g.addTask { (t, try? await self.history(t)) } }
            for await (t, c) in g { out[t] = c }
        }
        return tickers.compactMap { t in out[t].map { (t, $0) } }
    }
    /// Everything about one company or fund.
    func security(_ ticker: String) async throws -> Security {
        let s: Slot<Security> = slot("security:" + ticker)
        await s.refresh(3600) { try await Yahoo.shared.security(ticker) }
        guard let v = s.value else { throw FeedError(s.error?.contains("404") == true ? "Yahoo does not know \(ticker)" : s.error ?? "No answer") }
        return v
    }
}

/// Shows data once it has arrived, keeps it fresh while on screen, and says so plainly when it cannot.
struct Loaded<V>: View {
    @Environment(Desk.self) var d
    let key: String, age: Double, load: @MainActor () async throws -> V, content: (V) -> AnyView

    init(_ key: String, every age: Double, load: @escaping @MainActor () async throws -> V, @ViewBuilder content: @escaping (V) -> some View) {
        self.key = key
        self.age = age
        self.load = load
        self.content = { AnyView(content($0)) }
    }

    var body: some View {
        let slot: Slot<V> = d.library.slot(key)
        VStack(spacing: 0) {
            if let v = slot.value {
                content(v).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                if slot.error != nil, Date().timeIntervalSince1970 - slot.at > max(age * 3, 60) {
                    Text("Not updated since \(Fmt.clock(Int(slot.at))) GMT").font(T.mono(10)).foregroundStyle(T.gold).padding(3)
                }
            } else if let e = slot.error {
                Message(e)
            } else {
                Busy("Loading")
            }
        }
        .id(key)
        .task(id: key) {
            while !Task.isCancelled {
                await slot.refresh(age, load)
                let due = slot.error == nil ? slot.at + age - Date().timeIntervalSince1970 : slot.pause
                try? await Task.sleep(for: .seconds(max(due, 1)))
            }
        }
    }
}

/// A short, centred explanation where a widget has nothing to show.
struct Message: View {
    let text: String
    init(_ s: String) { text = s }
    var body: some View {
        Text(text).font(T.mono(11.5)).foregroundStyle(T.dim).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity).padding(14)
    }
}
