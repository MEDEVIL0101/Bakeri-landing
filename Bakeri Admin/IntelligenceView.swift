//
//  IntelligenceView.swift
//  Bakeri Admin
//
//  Decision screen: what's happening (KPIs), what will happen (forecast +
//  scenario planner), what needs doing (ranked signals), where vendors drop
//  off (funnel) and how every vendor is doing (health table).
//

import SwiftUI
import Charts

struct IntelligenceView: View {
    var onNavigateToUser: (UUID) -> Void = { _ in }
    var onOpenPipeline: () -> Void = {}

    @State private var snapshot: IntelSnapshot?
    @State private var prospects: [CRMProspect] = []
    @State private var isLoading = false
    @State private var errorText: String?

    // Scenario planner
    @State private var pipelineConversion = 1.0   // × the stage win rates
    @State private var atRiskRecovered = 0.5
    @State private var monthlyGrowth = 0.05
    @State private var stripeAdoption = 0.5

    @State private var healthFilter: HealthStatus?
    @State private var sort: HealthSort = .attention

    enum HealthSort: String, CaseIterable { case attention = "Needs attention", value = "Order value", score = "Health score", recent = "Last order" }

    private var vendors: [IntelVendor] { snapshot?.vendors ?? [] }
    private var weekly: [IntelWeek] { snapshot?.weekly ?? [] }
    private var forecast: [Intel.ForecastPoint] { Intel.forecast(weekly) }
    private var signals: [IntelSignal] { Intel.signals(vendors: vendors, prospects: prospects) }

    private var gtv30: Double { vendors.map(\.gtv_30).reduce(0, +) }
    private var gtvPrev30: Double { vendors.map(\.gtv_prev30).reduce(0, +) }
    private var forecast30: (value: Double, low: Double, high: Double) {
        let next = forecast.prefix(4)
        let scale = 30.0 / 28.0
        return (next.map(\.value).reduce(0, +) * scale, next.map(\.low).reduce(0, +) * scale, next.map(\.high).reduce(0, +) * scale)
    }
    private var atRisk: [IntelVendor] { vendors.filter { $0.health.status == .atRisk } }
    private var sellingAverage: Double {
        let selling = vendors.filter { $0.orders_30 > 0 }
        return selling.isEmpty ? 0 : selling.map(\.gtv_30).reduce(0, +) / Double(selling.count)
    }
    /// Expected new selling vendors from the open pipeline (stage win rates × conversion multiplier).
    private var expectedNewVendors: Double {
        prospects.filter(\.crmStage.isOpen)
            .map { (Intel.stageWinRate[$0.crmStage] ?? 0) * pipelineConversion }.reduce(0, +)
    }

    var body: some View {
        ZStack {
            DS.pageBg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    if let errorText {
                        Text(errorText).font(.system(size: 12)).foregroundStyle(DS.danger).cardStyle()
                    }
                    if snapshot == nil && isLoading {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 300)
                    } else if snapshot != nil {
                        kpis
                        HStack(alignment: .top, spacing: 16) {
                            forecastCard.frame(maxWidth: .infinity)
                            scenarioCard.frame(width: 360)
                        }
                        HStack(alignment: .top, spacing: 16) {
                            signalsCard.frame(maxWidth: .infinity)
                            funnelCard.frame(width: 360)
                        }
                        healthTable
                    }
                }
                .padding(28)
            }
        }
        .task { await load() }
    }

    // MARK: - Header + KPIs

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Intelligence").font(DS.display(30)).tracking(-0.7).foregroundStyle(DS.textPrimary)
                Text("Every vendor, order, visit and prospect in one place, scored and forecast. Updated \(CRMDate.relative(CRMDate.parse(snapshot?.generated_at))).")
                    .font(.system(size: 12)).foregroundStyle(DS.textSecondary)
            }
            Spacer()
            Button { Task { await load() } } label: {
                if isLoading { ProgressView().scaleEffect(0.5).frame(width: 14, height: 14) }
                else { Label("Refresh", systemImage: "arrow.clockwise") }
            }
        }
    }

    // MARK: - Drill-downs (Drill.swift)

    private var last30: (from: Date, to: Date) { (Date().addingTimeInterval(-30 * 86_400), Date()) }

    private func vendorRows(_ list: [IntelVendor], value: (IntelVendor) -> Double? = { _ in nil },
                            sub: (IntelVendor) -> String = { $0.health.reasons.prefix(2).joined(separator: " · ") }) -> [DrillRow] {
        list.map { DrillRow(id: $0.id.uuidString, userId: $0.id, title: $0.displayName, subtitle: sub($0),
                            value: value($0), at: $0.lastOrder) }
    }
    /// The weeks the forecast is built from (server weeks start Monday 00:00 UTC).
    private var weekRows: [DrillRow] {
        weekly.map { w in
            DrillRow(id: w.week, title: "Week of \(w.date.formatted(.dateTime.month(.abbreviated).day()))",
                     subtitle: "\(w.orders) orders · \(w.active_vendors) vendors selling · \(w.visits) storefront visits",
                     value: w.gtv, at: weekStart(w))
        }
    }
    private func weekStart(_ w: IntelWeek) -> Date {
        ISO8601DateFormatter().date(from: "\(w.week)T00:00:00Z") ?? w.date
    }

    private var kpis: some View {
        let change = gtvPrev30 > 0 ? (gtv30 - gtvPrev30) / gtvPrev30 : 0
        let f = forecast30
        let atRiskValue = atRisk.map(\.monthlyValue).reduce(0, +)
        return HStack(spacing: 14) {
            kpi("Order value, last 30 days", Intel.money(gtv30),
                sub: "\(change >= 0 ? "▲" : "▼") \(Intel.pct(abs(change))) vs previous 30 days",
                subColor: change >= 0 ? DS.success : DS.danger, accent: DS.brand,
                drill: .query("Orders, last 30 days", "orders", from: last30.from, to: last30.to, unit: .money))
            kpi("Forecast, next 30 days", Intel.money(f.value),
                sub: "80% range \(Intel.money(f.low)) – \(Intel.money(f.high))", accent: DS.info,
                drill: .rows("Weeks the forecast is built from", weekRows,
                             note: "Forecast = the trend of the last 12 full weeks of order value, projected 4 weeks ahead (× 30/28).",
                             unit: .money, noun: ("week", "weeks")))
            kpi("Vendors at risk", "\(atRisk.count)",
                sub: "≈ \(Intel.money(atRiskValue)) a month in orders at stake", subColor: atRisk.isEmpty ? DS.textSecondary : DS.danger,
                accent: DS.warning,
                drill: .rows("Vendors at risk", vendorRows(atRisk, value: { $0.monthlyValue }),
                             note: "Value = their usual monthly order value.", unit: .money, noun: ("vendor", "vendors")))
            kpi("Pipeline, expected vendors", String(format: "%.1f", expectedNewVendors),
                sub: "≈ \(Intel.money(expectedNewVendors * sellingAverage)) a month once selling", accent: DS.success,
                drill: .rows("Open pipeline", pipelineRows,
                             note: "Expected vendors = the sum of each prospect’s chance of becoming a selling vendor (by stage).",
                             noun: ("prospect", "prospects")))
        }
    }

    private var pipelineRows: [DrillRow] {
        prospects.filter(\.crmStage.isOpen).map { p in
            let chance = (Intel.stageWinRate[p.crmStage] ?? 0) * pipelineConversion
            return DrillRow(id: p.id.uuidString, userId: p.user_id, title: p.displayName,
                            subtitle: "\(p.crmStage.label) · \(Intel.pct(chance)) chance", value: chance,
                            display: String(format: "%.2f", chance))
        }
    }

    private func kpi(_ label: String, _ value: String, sub: String, subColor: Color = DS.textSecondary, accent: Color,
                     drill: DrillTarget) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label.uppercased()).font(.system(size: 9, weight: .bold)).tracking(0.8).foregroundStyle(DS.textTertiary)
            Text(value).font(.system(size: 24, weight: .bold, design: .default)).foregroundStyle(DS.textPrimary)
            Text(sub).font(.system(size: 11)).foregroundStyle(subColor).lineLimit(2)
            Rectangle().fill(accent).frame(height: 3).clipShape(Capsule())
        }
        .cardStyle()
        .frame(maxWidth: .infinity)
        .drill(drill)
    }

    // MARK: - Forecast

    private var forecastCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel(text: "Weekly order value: actual and forecast")
                Spacer()
                Text("Trend of the last 12 full weeks, 80% band").font(.system(size: 10)).foregroundStyle(DS.textTertiary)
            }
            Chart {
                ForEach(weekly) { w in
                    BarMark(x: .value("Week", w.date, unit: .weekOfYear), y: .value("Order value", w.gtv))
                        .foregroundStyle(DS.brand.opacity(0.75))
                        .cornerRadius(2)
                }
                ForEach(forecast) { p in
                    AreaMark(x: .value("Week", p.date, unit: .weekOfYear),
                             yStart: .value("Low", p.low), yEnd: .value("High", p.high))
                        .foregroundStyle(DS.info.opacity(0.15))
                    LineMark(x: .value("Week", p.date, unit: .weekOfYear), y: .value("Forecast", p.value))
                        .foregroundStyle(DS.info)
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { v in
                    AxisGridLine().foregroundStyle(DS.cardBorder.opacity(0.5))
                    AxisValueLabel { if let d = v.as(Double.self) { Text("$\(Int(d))").font(.system(size: 10)) } }
                }
            }
            .frame(height: 220)
            .chartDrill(Date.self) { d in
                guard let w = weekly.last(where: { weekStart($0) <= d }) else { return nil }
                let start = weekStart(w)
                return .query("Orders, week of \(w.date.formatted(.dateTime.month(.abbreviated).day()))", "orders",
                              from: start, to: start.addingTimeInterval(7 * 86_400), unit: .money)
            }
            HStack(spacing: 16) {
                legend(DS.brand, "Actual")
                legend(DS.info, "Forecast")
                Spacer()
                let thisQuarter = forecast.prefix(13).map(\.value).reduce(0, +)
                Text("Next 13 weeks: ≈ \(Intel.money(thisQuarter)) in orders")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(DS.textSecondary)
                    .drill(.rows("Weeks the forecast is built from", weekRows,
                                 note: "The next 13 weeks are the trend of these weeks projected forward.",
                                 unit: .money, noun: ("week", "weeks")))
            }
        }
        .cardStyle()
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
            Text(text).font(.system(size: 11)).foregroundStyle(DS.textSecondary)
        }
    }

    // MARK: - Scenario planner

    private var scenarioCard: some View {
        // Monthly order value in 90 days under the chosen assumptions.
        let base = forecast30.value
        let lost = atRisk.map(\.monthlyValue).reduce(0, +) * (1 - atRiskRecovered)
        let gained = expectedNewVendors * sellingAverage
        let grown = max(0, base - lost + gained) * pow(1 + monthlyGrowth, 3)
        let fees = grown * stripeAdoption * Intel.feeRate
        return VStack(alignment: .leading, spacing: 14) {
            SectionLabel(text: "Scenario planner: 90 days out")
            slider("Pipeline conversion", value: $pipelineConversion, range: 0...3,
                   label: pipelineConversion == 1 ? "As forecast" : "\(String(format: "%.1f", pipelineConversion))× forecast",
                   help: "New 5%, Contacted 10%, Replied 30%, Onboarding 50% to selling")
            slider("At-risk vendors saved", value: $atRiskRecovered, range: 0...1, label: Intel.pct(atRiskRecovered),
                   help: "\(atRisk.count) vendors flagged at risk")
            slider("Growth from marketing", value: $monthlyGrowth, range: 0...0.3, label: "\(Intel.pct(monthlyGrowth)) / month",
                   help: "Extra growth on existing vendors")
            slider("Paid through Bakerï checkout", value: $stripeAdoption, range: 0...1, label: Intel.pct(stripeAdoption),
                   help: "Share of order value Bakerï earns 5% on")
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Text("Monthly order value").font(.system(size: 11)).foregroundStyle(DS.textSecondary)
                let steps = [
                    DrillRow(id: "1", title: "Forecast, next 30 days", subtitle: "trend of the last 12 weeks", value: base),
                    DrillRow(id: "2", title: "At-risk vendors not saved", subtitle: "\(atRisk.count) at risk × \(Intel.pct(1 - atRiskRecovered)) lost", value: -lost),
                    DrillRow(id: "3", title: "New vendors from the pipeline", subtitle: String(format: "%.1f expected × %@ a month each", expectedNewVendors, Intel.money(sellingAverage)), value: gained),
                    DrillRow(id: "4", title: "Growth from marketing", subtitle: "\(Intel.pct(monthlyGrowth)) a month for 3 months", value: grown - max(0, base - lost + gained)),
                ]
                Text(Intel.money(grown)).font(.system(size: 26, weight: .bold, design: .default)).foregroundStyle(DS.textPrimary)
                    .drill(.rows("Monthly order value in 90 days", steps,
                                 note: "How the scenario adds up, from the sliders above.", unit: .money, noun: ("step", "steps")))
                Text("Bakerï fees ≈ \(Intel.money(fees)) / month, plus plan subscriptions")
                    .font(.system(size: 11)).foregroundStyle(DS.success)
                    .drill(.rows("Bakerï fees in 90 days", steps + [
                        DrillRow(id: "5", title: "× paid through Bakerï checkout × 5%",
                                 subtitle: "\(Intel.pct(stripeAdoption)) × \(Intel.pct(Intel.feeRate))", display: Intel.money(fees))],
                                 note: "Fees = monthly order value × share paid through checkout × the fee rate.",
                                 unit: .money, noun: ("step", "steps")))
            }
        }
        .cardStyle()
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, label: String, help: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(DS.textPrimary)
                Spacer()
                Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(DS.brand)
            }
            Slider(value: value, in: range)
            Text(help).font(.system(size: 10)).foregroundStyle(DS.textTertiary)
        }
    }

    // MARK: - Signals

    private var signalsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel(text: "Signals: what to act on, biggest impact first")
                Spacer()
                Text("\(signals.count)").font(.system(size: 11, weight: .semibold)).foregroundStyle(DS.textTertiary)
                    .drill(.rows("Signals", signals.map {
                        DrillRow(id: $0.id.uuidString, userId: $0.vendorId, title: $0.title, subtitle: $0.detail, value: $0.impact)
                    }, note: "Value = estimated monthly order value at stake.", unit: .money, noun: ("signal", "signals")))
            }
            if signals.isEmpty {
                Text("Nothing needs attention right now.").font(.system(size: 12)).foregroundStyle(DS.textTertiary)
            }
            ForEach(signals.prefix(14)) { s in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: s.icon).foregroundStyle(s.color).frame(width: 18)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(s.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(DS.textPrimary)
                        Text(s.detail).font(.system(size: 11)).foregroundStyle(DS.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    if let id = s.vendorId {
                        Button("Open vendor") { onNavigateToUser(id) }.buttonStyle(.link).font(.system(size: 11))
                    } else if s.kind == .pipeline {
                        Button("Open pipeline") { onOpenPipeline() }.buttonStyle(.link).font(.system(size: 11))
                    }
                }
                Divider()
            }
        }
        .cardStyle()
    }

    // MARK: - Funnel

    private var funnelCard: some View {
        let steps = Intel.funnel(vendors: vendors, prospects: prospects)
        let top = Double(max(1, steps.first?.count ?? 1))
        return VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "Vendor funnel")
            ForEach(Array(steps.enumerated()), id: \.element.id) { i, step in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(step.label).font(.system(size: 11)).foregroundStyle(DS.textPrimary)
                        Spacer()
                        Text("\(step.count)").font(.system(size: 12, weight: .bold)).foregroundStyle(DS.textPrimary)
                            .drill(funnelDrill(i, step.label))
                        if i > 0, steps[i - 1].count > 0 {
                            Text(Intel.pct(Double(step.count) / Double(steps[i - 1].count)))
                                .font(.system(size: 10)).foregroundStyle(DS.textTertiary).frame(width: 34, alignment: .trailing)
                        } else {
                            Spacer().frame(width: 34)
                        }
                    }
                    GeometryReader { g in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(DS.brand.opacity(0.25 + 0.75 * Double(step.count) / top))
                            .frame(width: max(4, g.size.width * Double(step.count) / top))
                    }
                    .frame(height: 8)
                }
            }
            Text("Percentages are conversion from the step above. The biggest drop is where to focus.")
                .font(.system(size: 10)).foregroundStyle(DS.textTertiary)
        }
        .cardStyle()
    }

    /// Who each vendor-funnel step counts (same tests as Intel.funnel).
    private func funnelDrill(_ i: Int, _ label: String) -> DrillTarget {
        let tests: [(IntelVendor) -> Bool] = [
            { _ in true }, { _ in true },
            { $0.active_listings > 0 || $0.orders_total > 0 }, { $0.orders_total > 0 },
            { $0.orders_total >= 5 }, { $0.orders_30 > 0 }, { $0.stripe_ready },
        ]
        var rows = vendorRows(vendors.filter(tests[min(i, tests.count - 1)]),
                              sub: { "\($0.orders_total) orders all time · \($0.active_listings) listings" })
        if i == 0 {
            rows += prospects.filter { $0.crmStage.isOpen && $0.user_id == nil }.map {
                DrillRow(id: $0.id.uuidString, title: $0.displayName, subtitle: "Pipeline · \($0.crmStage.label)")
            }
        }
        return .rows(label, rows, noun: i == 0 ? ("lead", "leads") : ("vendor", "vendors"))
    }

    // MARK: - Vendor health

    private var sortedVendors: [IntelVendor] {
        let list = vendors.filter { healthFilter == nil || $0.health.status == healthFilter }
        switch sort {
        case .attention: return list.sorted { ($0.health.status.order, -$0.monthlyValue) < ($1.health.status.order, -$1.monthlyValue) }
        case .value:     return list.sorted { $0.gtv_30 > $1.gtv_30 }
        case .score:     return list.sorted { $0.health.score > $1.health.score }
        case .recent:    return list.sorted { ($0.lastOrder ?? .distantPast) > ($1.lastOrder ?? .distantPast) }
        }
    }

    private var healthTable: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                SectionLabel(text: "Vendor health")
                ForEach(HealthStatus.allCases, id: \.self) { s in
                    let n = vendors.filter { $0.health.status == s }.count
                    Button {
                        healthFilter = healthFilter == s ? nil : s
                    } label: {
                        Text("\(s.rawValue) \(n)").font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(s.color.opacity(healthFilter == s ? 0.3 : 0.12))
                            .foregroundStyle(s.color).clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Picker("Sort", selection: $sort) {
                    ForEach(HealthSort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .frame(width: 200)
            }
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                GridRow {
                    ForEach(["Vendor", "Health", "Orders 30d", "Value 30d", "Last order", "Visits 30d", "Last in app", "Stripe", ""], id: \.self) {
                        Text($0.uppercased()).font(.system(size: 9, weight: .bold)).tracking(0.6).foregroundStyle(DS.textTertiary)
                    }
                }
                Divider().gridCellUnsizedAxes(.horizontal)
                ForEach(sortedVendors) { v in
                    let h = v.health
                    GridRow {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(v.displayName).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                            Text(h.reasons.prefix(2).joined(separator: " · ")).font(.system(size: 10))
                                .foregroundStyle(DS.textTertiary).lineLimit(1)
                        }
                        .frame(minWidth: 220, alignment: .leading)
                        .help(h.reasons.joined(separator: "\n"))
                        HStack(spacing: 6) {
                            Text("\(h.score)").font(.system(size: 12, weight: .bold, design: .default))
                                .drill(.rows("\(v.displayName): health \(h.score)", h.reasons.enumerated().map {
                                    DrillRow(id: "\($0.offset)", title: $0.element) }, note: "Why this score.", noun: ("reason", "reasons")))
                            Text(h.status.rawValue).font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(h.status.color.opacity(0.14)).foregroundStyle(h.status.color).clipShape(Capsule())
                        }
                        HStack(spacing: 4) {
                            Text("\(v.orders_30)").font(.system(size: 12))
                                .drill(.query("\(v.displayName): orders, last 30 days", "orders", from: last30.from, to: last30.to,
                                              key: v.id.uuidString, unit: .money))
                            if let t = v.orderTrend {
                                Text("\(t >= 0 ? "▲" : "▼")\(Intel.pct(abs(t)))").font(.system(size: 10))
                                    .foregroundStyle(t >= 0 ? DS.success : DS.danger)
                            }
                        }
                        Text(Intel.money(v.gtv_30)).font(.system(size: 12))
                            .drill(.query("\(v.displayName): orders, last 30 days", "orders", from: last30.from, to: last30.to,
                                          key: v.id.uuidString, unit: .money))
                        Text(v.daysSinceOrder.map { $0 == 0 ? "Today" : "\($0)d ago" } ?? "Never").font(.system(size: 12))
                            .drill(.query("\(v.displayName): all orders", "orders", key: v.id.uuidString, unit: .money))
                        Text("\(v.visits_30)").font(.system(size: 12))
                            .drill(.query("\(v.displayName): storefront visitors, last 30 days", "shop_visitors",
                                          from: last30.from, to: last30.to, key: v.id.uuidString,
                                          note: "Value = page views; together they make the visits number.", unit: .count,
                                          noun: ("visitor", "visitors")))
                        Text(v.daysSinceSeen.map { $0 == 0 ? "Today" : "\($0)d ago" } ?? "Never").font(.system(size: 12))
                        Image(systemName: v.stripe_ready ? "checkmark.circle.fill" : "xmark.circle")
                            .foregroundStyle(v.stripe_ready ? DS.success : DS.textTertiary)
                        Button("Open") { onNavigateToUser(v.id) }.buttonStyle(.link).font(.system(size: 11))
                    }
                }
            }
            .scrollsHorizontally(minWidth: 1000)
            Text("Health = recent sales (35) + momentum vs last month (20) + time in the app (20) + storefront traffic (10) + setup (15). Hover a vendor for the full reasons.")
                .font(.system(size: 10)).foregroundStyle(DS.textTertiary)
        }
        .cardStyle()
    }

    // MARK: - Load

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            async let s = SupabaseAdminService.shared.fetchIntelligence()
            async let p = SupabaseAdminService.shared.fetchProspects()
            snapshot = try await s
            prospects = ((try? await p) ?? []).filter { $0.user_id.map { !StarredUsers.shared.isTeam($0) } ?? true }
            errorText = nil
        } catch {
            errorText = "Couldn't load: \(error.localizedDescription)"
        }
    }
}
