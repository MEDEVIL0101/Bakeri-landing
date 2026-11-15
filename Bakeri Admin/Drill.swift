//
//  Drill.swift
//  Bakeri Admin
//
//  Every number in the Admin can be investigated (Harvey 2026-11-15): clicking
//  it opens the rows behind it — the users who signed up, the orders that make
//  up a GTV, the visitors behind a traffic figure, the Stripe payments behind
//  revenue. A number and its drill-down come from the same data, so the count
//  of rows (or the sum of their values) is the number that was clicked.
//
//    KPICard(..., drill: .query("Sign-ups", "users", from: a, to: b))
//    Text("\(n)").drill(.rows("Bakers", rows))
//
//  Sources: admin_drill() (server, see 20261115000001_admin_drill.sql), rows a
//  screen already has, or Stripe revenue lines (admin-platform-revenue).
//

import SwiftUI
import AppKit
import Charts

struct DrillRow: Decodable, Identifiable, Hashable {
    var id: String
    var user_id: UUID?
    var order_id: UUID?
    var title: String
    var subtitle: String?
    var value: Double?
    var display: String?
    var at: String?

    init(id: String, userId: UUID? = nil, orderId: UUID? = nil, title: String, subtitle: String? = nil,
         value: Double? = nil, display: String? = nil, at: Date? = nil) {
        self.id = id; self.user_id = userId; self.order_id = orderId
        self.title = title; self.subtitle = subtitle; self.value = value; self.display = display
        self.at = at.map { ISO8601DateFormatter().string(from: $0) }
    }

    var date: Date? {
        guard let at else { return nil }
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: at) ?? ISO8601DateFormatter().date(from: at)
            ?? ISO8601DateFormatter().date(from: at.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression))
    }
}

/// What a clicked number is made of.
struct DrillTarget: Identifiable {
    enum Source {
        /// admin_drill(metric, from, to, key) on the server.
        case query(metric: String, from: Date?, to: Date?, key: String?)
        /// Rows the screen already has.
        case rows([DrillRow])
        /// Stripe balance transactions behind Bakerï revenue. category: fees | subscriptions | costs | payouts | all
        case revenue(category: String, from: Date?, to: Date?)
        /// Several admin_drill queries added together (e.g. one per week, when a
        /// number is the sum of weekly counts).
        case queries([(metric: String, from: Date?, to: Date?, key: String?)])
    }
    /// How each row's value reads: a count, a dollar amount, or not shown.
    enum Unit { case count, money, none }

    let id = UUID()
    var title: String
    var note: String?
    var source: Source
    var unit: Unit = .none
    /// What one row is ("person", "order"…), for the "12 people" line.
    var noun: (one: String, many: String) = ("row", "rows")

    static func query(_ title: String, _ metric: String, from: Date? = nil, to: Date? = nil, key: String? = nil,
                      note: String? = nil, unit: Unit = .none, noun: (String, String)? = nil) -> DrillTarget {
        DrillTarget(title: title, note: note, source: .query(metric: metric, from: from, to: to, key: key),
                    unit: unit, noun: noun ?? Self.defaultNoun(metric))
    }
    static func rows(_ title: String, _ rows: [DrillRow], note: String? = nil, unit: Unit = .none,
                     noun: (String, String) = ("row", "rows")) -> DrillTarget {
        DrillTarget(title: title, note: note, source: .rows(rows), unit: unit, noun: noun)
    }
    static func revenue(_ title: String, _ category: String, from: Date?, to: Date?, note: String? = nil) -> DrillTarget {
        DrillTarget(title: title, note: note, source: .revenue(category: category, from: from, to: to),
                    unit: .money, noun: ("payment", "payments"))
    }

    private static func defaultNoun(_ metric: String) -> (String, String) {
        switch metric {
        case "orders": return ("order", "orders")
        case "site_sessions": return ("visit", "visits")
        case "tickets": return ("ticket", "tickets")
        case "shop_visits", "active_vendors", "first_checkout_sales": return ("shop", "shops")
        case "crm_added", "crm_contacted", "crm_replied": return ("prospect", "prospects")
        case "site_visitors": return ("visitor", "visitors")
        default: return ("person", "people")
        }
    }
}

// MARK: - Opening a user from anywhere

private struct OpenUserKey: EnvironmentKey { static let defaultValue: ((UUID) -> Void)? = nil }
extension EnvironmentValues {
    /// Shows a user's dossier (set once by ContentView).
    var adminOpenUser: ((UUID) -> Void)? {
        get { self[OpenUserKey.self] }
        set { self[OpenUserKey.self] = newValue }
    }
}

// MARK: - Making a view drillable

extension View {
    /// Clicking this view opens what the number is made of. nil = not clickable.
    func drill(_ target: @autoclosure @escaping () -> DrillTarget?) -> some View {
        modifier(DrillModifier(make: target))
    }
}

private struct DrillModifier: ViewModifier {
    let make: () -> DrillTarget?
    @State private var shown: DrillTarget?
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                // A hairline under the number while hovering: it can be clicked.
                if hovering { Rectangle().fill(DS.brand.opacity(0.5)).frame(height: 1).offset(y: 1) }
            }
            .onHover { inside in
                hovering = inside
                if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            }
            .onTapGesture { shown = make() }
            .help("Click to see what this number is made of")
            .sheet(item: $shown) { DrillSheet(target: $0) }
    }
}

// MARK: - The sheet

struct DrillSheet: View {
    let target: DrillTarget
    @Environment(\.dismiss) private var dismiss
    @Environment(\.adminOpenUser) private var openUser

    @State private var rows: [DrillRow] = []
    @State private var loading = true
    @State private var error: String?
    @State private var search = ""
    @State private var openOrder: AdminOrder?
    @State private var sortNewest = true
    @State private var sortByValue = false

    private var shown: [DrillRow] {
        var r = rows
        if !search.isEmpty {
            r = r.filter { ($0.title + " " + ($0.subtitle ?? "")).localizedCaseInsensitiveContains(search) }
        }
        if sortByValue { return r.sorted { ($0.value ?? 0) > ($1.value ?? 0) } }
        return r.sorted { a, b in
            let (x, y) = (a.date ?? .distantPast, b.date ?? .distantPast)
            return sortNewest ? x > y : x < y
        }
    }
    private var total: Double { shown.compactMap(\.value).reduce(0, +) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            if loading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error {
                Text(error).font(.system(size: 12)).foregroundStyle(DS.danger).padding(20)
                Spacer()
            } else if shown.isEmpty {
                Text(rows.isEmpty ? "Nothing behind this number in this range." : "No matches.")
                    .font(.system(size: 13)).foregroundStyle(DS.textTertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(shown) { row in
                    rowView(row)
                        .listRowSeparator(.visible)
                }
                .listStyle(.plain)
            }
        }
        .frame(width: 680, height: 640)
        .background(DS.pageBg)
        .task { await load() }
        .sheet(item: $openOrder) { order in
            VStack(spacing: 0) {
                HStack { Spacer(); Button("Done") { openOrder = nil }.keyboardShortcut(.cancelAction) }.padding(12)
                OrderAdminDetailView(order: order)
            }
            .frame(width: 720, height: 720)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(target.title).font(DS.display(22)).foregroundStyle(DS.textPrimary)
                    if !loading && error == nil {
                        Text(summary).font(.system(size: 12, weight: .medium)).foregroundStyle(DS.textSecondary)
                    }
                    if let note = target.note {
                        Text(note).font(.system(size: 11)).foregroundStyle(DS.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(DS.textTertiary)
                    TextField("Search", text: $search).textFieldStyle(.plain).font(.system(size: 13))
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(DS.cardBg)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DS.cardBorder))
                Picker("", selection: Binding(
                    get: { sortByValue ? 2 : sortNewest ? 0 : 1 },
                    set: { sortByValue = $0 == 2; sortNewest = $0 != 1 })) {
                    Text("Newest first").tag(0)
                    Text("Oldest first").tag(1)
                    if target.unit != .none { Text(target.unit == .money ? "Largest first" : "Most first").tag(2) }
                }
                .labelsHidden().frame(width: 140)
                Button { copyCSV() } label: { Label("Copy", systemImage: "doc.on.doc") }
                    .help("Copy these rows (CSV) to paste into a spreadsheet")
            }
        }
        .padding(20)
        .background(DS.cardBg)
    }

    private var summary: String {
        let n = shown.count
        var s = "\(n) \(n == 1 ? target.noun.one : target.noun.many)"
        switch target.unit {
        case .money: s += " · \(money(total)) total"
        case .count: if total != Double(n) { s += " · \(Int(total)) total" }
        case .none: break
        }
        if !search.isEmpty { s += " matching “\(search)” (of \(rows.count))" }
        return s
    }

    @ViewBuilder private func rowView(_ row: DrillRow) -> some View {
        let opensUser = row.user_id != nil && openUser != nil
        let opensOrder = row.order_id != nil
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(row.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.textPrimary).lineLimit(2)
                if let s = row.subtitle, !s.isEmpty {
                    Text(s).font(.system(size: 11)).foregroundStyle(DS.textSecondary).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                if let v = valueText(row) {
                    Text(v).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(DS.textPrimary)
                }
                if let d = row.date {
                    Text(d.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(size: 10)).foregroundStyle(DS.textTertiary)
                }
            }
            if opensOrder || opensUser {
                Menu {
                    if opensOrder { Button("Open order") { Task { await showOrder(row.order_id!) } } }
                    if opensUser {
                        Button(opensOrder ? "Open vendor" : "Open user") { dismiss(); openUser?(row.user_id!) }
                    }
                } label: { Image(systemName: "arrow.right.circle") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            if let o = row.order_id { Task { await showOrder(o) } }
            else if let u = row.user_id, let openUser { dismiss(); openUser(u) }
        }
    }

    private func valueText(_ row: DrillRow) -> String? {
        if let d = row.display { return d }
        guard let v = row.value else { return nil }
        switch target.unit {
        case .money: return money(v)
        case .count: return "\(Int(v))"
        case .none: return nil
        }
    }

    private func money(_ v: Double) -> String {
        let f = NumberFormatter(); f.numberStyle = .currency; f.currencyCode = "CAD"; f.maximumFractionDigits = 2
        return f.string(from: NSNumber(value: v)) ?? "$\(v)"
    }

    private func showOrder(_ id: UUID) async {
        openOrder = try? await SupabaseAdminService.shared.fetchOrder(id: id)
    }

    private func copyCSV() {
        func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        let lines = ["Name,Details,Value,Date"] + shown.map {
            [q($0.title), q($0.subtitle ?? ""), q(valueText($0) ?? ""), q($0.date?.formatted() ?? "")].joined(separator: ",")
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    }

    private func load() async {
        loading = true
        do {
            switch target.source {
            case .rows(let r): rows = r
            case let .query(metric, from, to, key):
                rows = try await SupabaseAdminService.shared.fetchDrill(metric: metric, from: from, to: to, key: key)
            case let .revenue(category, from, to):
                rows = try await SupabaseAdminService.shared.fetchRevenueLines(category: category, from: from, to: to)
            case .queries(let parts):
                var all: [DrillRow] = []
                for (i, q) in parts.enumerated() {
                    let part = try await SupabaseAdminService.shared.fetchDrill(metric: q.metric, from: q.from, to: q.to, key: q.key)
                    all += part.map { var r = $0; r.id = "\(i):\(r.id)"; return r }
                }
                rows = all
            }
            error = nil
        } catch {
            self.error = "Couldn’t load the details: \(error.localizedDescription)"
        }
        loading = false
    }
}

// MARK: - Charts: click a bar / day to see what it's made of

extension View {
    /// Clicking the chart at an x value (a day, an hour…) opens what that point
    /// is made of. Apply to a Chart.
    func chartDrill<X: Plottable>(_ type: X.Type, _ make: @escaping (X) -> DrillTarget?) -> some View {
        modifier(ChartDrillModifier(make: make))
    }
}

private struct ChartDrillModifier<X: Plottable>: ViewModifier {
    let make: (X) -> DrillTarget?
    @State private var shown: DrillTarget?

    func body(content: Content) -> some View {
        content
            .chartOverlay { proxy in
                GeometryReader { g in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onTapGesture { location in
                            guard let plot = proxy.plotFrame else { return }
                            let x = location.x - g[plot].origin.x
                            if let v: X = proxy.value(atX: x) { shown = make(v) }
                        }
                        .onHover { inside in if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() } }
                }
            }
            .help("Click a point to see what it's made of")
            .sheet(item: $shown) { DrillSheet(target: $0) }
    }
}

/// [start of day, start of next day) for a chart's clicked date.
func drillDay(_ d: Date) -> (from: Date, to: Date) {
    let cal = Calendar.current
    let s = cal.startOfDay(for: d)
    return (s, cal.date(byAdding: .day, value: 1, to: s)!)
}

/// "Nov 14" for drill titles.
func drillDayTitle(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }
