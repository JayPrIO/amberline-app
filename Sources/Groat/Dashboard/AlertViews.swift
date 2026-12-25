import GroatCore
import SwiftUI

/// Makes a price alert.
struct AlertSheet: View {
    @Environment(Desk.self) var d
    @Environment(\.dismiss) var close
    @Local private var ticker: String
    @Local private var test = PriceAlert.Test.above
    @Local private var level = ""
    @Local private var note = ""
    @Local private var repeats = false
    @Local private var asking = false
    @Local private var touched = false
    @FocusState private var on: Bool

    init(ticker: String) { _ticker = Local(initialValue: ticker) }

    var quote: Quote? { d.quotes[ticker] ?? d.details[ticker] }
    var value: Double? {
        let v = Double(level.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces))
        guard let v, v > 0, v.isFinite, v < 1e12 else { return nil }
        return test.isPercent && v > 100 ? nil : v
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Text("New price alert").font(T.mono(16, .bold)).foregroundStyle(T.white)
                Spacer()
                Button { asking = true } label: { Text("\(ticker) ▾") }.buttonStyle(GroatButton(big: true))
                    .popover(isPresented: $asking, arrowEdge: .bottom) { TickerSearch { ticker = $0; asking = false; touched = false; fetch() } }
            }
            if let q = quote {
                HStack(spacing: 10) {
                    Text(Fmt.price(q.last)).font(T.mono(22, .semibold)).foregroundStyle(T.white)
                    Text(Fmt.pct(q.pct / 100, 2)).font(T.mono(13)).foregroundStyle(T.sign(q.pct))
                    Text(q.name).font(T.mono(11.5)).foregroundStyle(T.dim).lineLimit(1)
                }
            } else { Text("Getting the price of \(ticker)").font(T.mono(12)).foregroundStyle(T.dim) }
            Text("Tell me when \(ticker)").font(T.mono(12)).foregroundStyle(T.dim)
            HStack(spacing: 4) { ForEach(PriceAlert.Test.allCases, id: \.self) { t in Button(t.words) { test = t; touched = true; on = true }.buttonStyle(GroatButton(on: t == test)) } }
            HStack(spacing: 8) {
                TextField(test.isPercent ? "5" : "Price", text: $level).textFieldStyle(.plain).font(T.mono(17, .semibold)).padding(.horizontal, 10)
                    .frame(width: 170, height: 36).background(T.field).overlay(Rectangle().strokeBorder(on ? T.mark : T.line)).focused($on).onSubmit { save() }
                    .onChange(of: level) { point() }.accessibilityLabel(test.isPercent ? "Percent" : "Price")
                if test.isPercent { Text("percent").font(T.mono(12)).foregroundStyle(T.dim) } else if let q = quote {
                    ForEach([-10.0, -5, 5, 10], id: \.self) { p in Button(Fmt.pct(p / 100, 0)) { touched = false; level = rounded(q.last * (1 + p / 100)) }.buttonStyle(GroatButton()) }
                }
            }
            if let hint { Text(hint).font(T.mono(11.5)).foregroundStyle(T.amber) }
            TextField("Note to yourself (optional)", text: $note).textFieldStyle(.plain).font(T.mono(12)).padding(.horizontal, 10).frame(height: 28).background(T.field).overlay(Rectangle().strokeBorder(T.line))
            Toggle("Keep watching after it goes off", isOn: $repeats).font(T.mono(12)).toggleStyle(.checkbox)
            Text("Alerts work while Groat is running, also in the menu bar. Stock prices can be up to 15 minutes late.").font(T.mono(11)).foregroundStyle(T.dim).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") { close() }.buttonStyle(GroatButton(big: true)).keyboardShortcut(.cancelAction)
                Button("Set alert") { save() }.buttonStyle(GroatButton(on: true, big: true)).disabled(value == nil)
            }
        }
        .padding(20).frame(width: 560).background(T.panel).onAppear { on = true; fetch() }
    }

    /// Until the user picks a direction, follow the price typed.
    func point() { if !touched, !test.isPercent, let v = value, let q = quote { test = v >= q.last ? .above : .below } }
    func rounded(_ v: Double) -> String { v.formatted(.number.precision(.significantDigits(1...(v >= 1000 ? 5 : 4))).grouping(.never).locale(Locale(identifier: "en_US_POSIX"))) }
    var hint: String? {
        guard let v = value, let q = quote else { return nil }
        let a = PriceAlert(ticker, test, v)
        if a.isMet(q) { return "That is already the case, so it goes off with the next fresh price." }
        return a.distance(q).map { "\(Fmt.pct($0)) from here." }
    }
    /// A ticker nobody asked for yet has no price, so get it once.
    func fetch() {
        guard quote == nil else { return }
        let t = ticker
        Task { if let q = try? await Yahoo.shared.quotes([Markets.feed(t)])[Markets.feed(t)] { d.details[t] = q } }
    }
    func save() {
        guard let v = value else { return }
        d.add(PriceAlert(ticker, test, v, note: note.trimmingCharacters(in: .whitespaces), repeats: repeats))
        close()
    }
}

/// Every price alert, with how far the price still has to go.
struct PriceAlertList: View {
    @Environment(Desk.self) var d
    var body: some View {
        let waiting = d.priceAlerts.filter(\.armed), done = d.priceAlerts.filter { !$0.armed }.sorted { ($0.fired ?? 0) > ($1.fired ?? 0) }
        GeometryReader { g in
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Text(d.priceAlerts.isEmpty ? "" : "\(waiting.count) waiting").font(T.mono(11)).foregroundStyle(T.dim)
                    Spacer()
                    if !done.isEmpty { Button("Clear finished") { d.priceAlerts.removeAll { !$0.armed && !$0.repeats } }.buttonStyle(GroatButton()) }
                    Button("New alert") { d.alertFor = d.boards.board.ticker(.gold) }.buttonStyle(GroatButton(on: true))
                }
                .lineLimit(1).padding(.horizontal, 8).padding(.vertical, 5)
                if d.priceAlerts.isEmpty { Message("No price alerts yet. Set one here, from the bell on any widget, or by typing NVDA ALRT 130.") } else {
                    ScrollView { LazyVStack(spacing: 0) { ForEach(waiting + done) { row($0, g.size.width) } } }
                }
            }
        }
    }
    func row(_ a: PriceAlert, _ width: CGFloat) -> some View {
        let q = d.quotes[a.ticker]
        return HStack(spacing: 8) {
            Button { d.open(a.ticker) } label: {
                HStack(spacing: 8) {
                    Image(systemName: a.armed ? "bell.fill" : a.repeats ? "bell.and.waves.left.and.right" : "checkmark").font(.system(size: 9)).foregroundStyle(a.armed ? T.gold : T.dim).frame(width: 14)
                    Text(a.ticker).foregroundStyle(T.white).fontWeight(.semibold)
                    Text(a.phrase).foregroundStyle(a.armed ? T.amber : T.dim)
                    if width > 520, !a.note.isEmpty { Text(a.note).foregroundStyle(T.dim) }
                    Spacer(minLength: 4)
                    Text(status(a, q)).foregroundStyle(a.armed ? T.white : T.dim)
                }
                .lineLimit(1).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(a.note.isEmpty ? a.title : "\(a.title). \(a.note)")
            if !a.armed, !a.repeats { icon("arrow.clockwise", "Set \(a.title) again") { change(a) { $0.armed = true; $0.fired = nil } } }
            icon("xmark", "Delete \(a.title)") { d.priceAlerts.removeAll { $0.id == a.id } }
        }
        .font(T.mono(11.5)).padding(.horizontal, 8).frame(height: 24)
        .overlay(alignment: .top) { Rectangle().fill(Color(0x181C1D)).frame(height: 1) }
    }
    func status(_ a: PriceAlert, _ q: Quote?) -> String {
        if !a.armed, let f = a.fired { return "went off \(Fmt.stamp(Int(f)))" }
        guard let q else { return "no price" }
        if a.isMet(q) { return "waits for a fresh price" }
        return a.distance(q).map { "\(Fmt.pct($0)) away" } ?? "\(Fmt.pct(q.pct / 100)) now"
    }
    func change(_ a: PriceAlert, _ f: (inout PriceAlert) -> Void) { if let i = d.priceAlerts.firstIndex(where: { $0.id == a.id }) { f(&d.priceAlerts[i]) } }
    func icon(_ n: String, _ label: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Image(systemName: n).font(.system(size: 9, weight: .bold)).foregroundStyle(T.dim).frame(width: 14, height: 20).contentShape(Rectangle()) }.buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}
