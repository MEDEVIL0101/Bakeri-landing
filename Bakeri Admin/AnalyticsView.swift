//
//  AnalyticsView.swift
//  Bakeri Admin
//
//  Full-width analytics with extended time-series and financial breakdown.
//

import SwiftUI
import Charts

struct AnalyticsView: View {
    var onNavigateToUser: ((UUID) -> Void)? = nil

    @State private var metrics:       [DailyMetric]       = []
    @State private var bakerSummary:  [BakerOrderSummary] = []
    @State private var isLoading      = true
    @State private var isLoadingSummary = false
    @State private var revenue:      PlatformRevenue?
    @State private var revenueError: String?
    /// Actual Bakerï fees from Stripe in the range, one row per payment (user_id = vendor).
    @State private var feeLines: [DrillRow] = []
    @State private var selectedRange: AdminDateRange = .thirtyDay
    @State private var customStart:   Date = Calendar.current.date(byAdding: .day, value: -30, to: Date())!
    @State private var customEnd:     Date = Date()

    // Daily metrics are fetched once, wide enough to cover every preset (including
    // All) — ranges just slice this client-side. The per-baker table is re-queried
    // for the selected window (see .task(id: rangeBounds)).
    private static let fetchWindowDays = 1100

    private var rangeBounds: RangeKey {
        let b = selectedRange.bounds(customStart: customStart, customEnd: customEnd)
        return RangeKey(start: b.start, end: b.end)
    }

    private var filtered: [DailyMetric] {
        metrics.within(rangeBounds.start, rangeBounds.end)
    }

    // Wider ranges need sparser axis gridlines or labels overlap.
    private var xAxisStrideDays: Int {
        let n = filtered.count
        if n <= 10  { return 1 }
        if n <= 45  { return 3 }
        if n <= 100 { return 7 }
        if n <= 200 { return 14 }
        return 30
    }

    private var totalGTV:      Double { filtered.map(\.gtv).reduce(0, +) }
    private var totalOrders:   Int    { filtered.map(\.orders).reduce(0, +) }
    private var totalNewUsers: Int    { filtered.map(\.newUsers).reduce(0, +) }
    private var avgDailyGTV:   Double { filtered.isEmpty ? 0 : totalGTV / Double(filtered.count) }
    private var peakDay:       DailyMetric? { filtered.max(by: { $0.gtv < $1.gtv }) }

    var body: some View {
        ZStack {
            DS.pageBg.ignoresSafeArea()
            if isLoading {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Loading analytics…")
                        .font(.system(size: 13)).foregroundStyle(DS.textSecondary)
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        header
                        platformPotentialSection
                        Divider().foregroundStyle(DS.cardBorder.opacity(0.7))
                        summaryStrip
                        Divider().foregroundStyle(DS.cardBorder.opacity(0.7))
                        PlatformRevenueCard(revenue: revenue, isLoading: isLoadingSummary,
                                            error: revenueError, rangePhrase: selectedRange.phrase,
                                            from: rangeBounds.start, to: rangeBounds.end)
                        Divider().foregroundStyle(DS.cardBorder.opacity(0.7))
                        gtvSection
                        Divider().foregroundStyle(DS.cardBorder.opacity(0.7))
                        revenueAndOrdersRow
                        Divider().foregroundStyle(DS.cardBorder.opacity(0.7))
                        registrationSection
                    }
                    .padding(32)
                }
            }
        }
        .task {
            metrics   = (try? await SupabaseAdminService.shared.fetchDailyMetrics(days: Self.fetchWindowDays)) ?? []
            isLoading = false
        }
        .task(id: rangeBounds) {
            isLoadingSummary = true
            let b = rangeBounds
            async let rows = SupabaseAdminService.shared.fetchPlatformSummary(from: b.start, to: b.end)
            async let rev  = SupabaseAdminService.shared.fetchPlatformRevenue(from: b.start, to: b.end)
            async let fees = SupabaseAdminService.shared.fetchRevenueLines(category: "fees", from: b.start, to: b.end)
            let summaryRows = (try? await rows) ?? []
            let feeRows = (try? await fees) ?? []
            var revResult: PlatformRevenue?
            var revError: String?
            do { revResult = try await rev } catch { revError = error.localizedDescription }
            guard !Task.isCancelled else { return }
            bakerSummary     = summaryRows
            feeLines         = feeRows
            revenue          = revResult
            revenueError     = revError
            isLoadingSummary = false
        }
    }

    // MARK: - Drill-downs (Drill.swift)

    private func orders(_ title: String, key: String? = nil, note: String? = nil) -> DrillTarget {
        .query("\(title) — \(selectedRange.phrase)", "orders", from: rangeBounds.start, to: rangeBounds.end,
               key: key, note: note, unit: .money)
    }

    // MARK: - Platform potential (selected range, all orders)

    private var allTimeGTV:     Double { bakerSummary.map(\.totalGTV).reduce(0, +) }
    private var allTimePaid:    Double { bakerSummary.map(\.paidGTV).reduce(0, +)  }
    private var allTimeOrders:  Int    { bakerSummary.map(\.orderCount).reduce(0, +) }

    private var platformPotentialSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    SectionLabel(text: "Orders by Baker — \(selectedRange.phrase.capitalized)")
                    if isLoadingSummary { ProgressView().scaleEffect(0.5).frame(width: 12, height: 12) }
                }
                Text("Every order bakers recorded in this range. Bakerï only earns on orders paid through Bakerï checkout; manual orders earn nothing. Fees are actual, from Stripe.")
                    .font(.system(size: 12)).foregroundStyle(DS.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Top-line tiles
            HStack(spacing: 14) {
                summaryTile("Order Value",       value: fmt(allTimeGTV),           sub: "total order value",        color: DS.brand,
                            drill: orders("Order value"))
                summaryTile("Through Checkout", value: fmt(allTimePaid),          sub: "paid through Bakerï",       color: DS.gold,
                            drill: orders("Paid through Bakerï checkout", key: "checkout"))
                summaryTile("Fees Earned",       value: revenue.map { fmt($0.totals.netFees, decimals: 2) } ?? "—", sub: "actual, from Stripe", color: DS.success,
                            drill: .revenue("Fees earned — \(selectedRange.phrase)", "fees", from: rangeBounds.start, to: rangeBounds.end))
                summaryTile("Total Orders",      value: "\(allTimeOrders)",         sub: "across all bakers",        color: DS.info,
                            drill: orders("Orders"))
            }

            // Per-baker breakdown table
            if bakerSummary.isEmpty {
                Text(isLoadingSummary ? "Loading…" : "No orders in this range")
                    .font(.system(size: 12)).foregroundStyle(DS.textTertiary)
                    .cardStyle()
            } else {
                VStack(spacing: 0) {
                    // Header row
                    HStack(spacing: 0) {
                        Text("BAKER").font(.system(size: 9, weight: .bold)).tracking(0.6)
                            .foregroundStyle(DS.textTertiary).frame(maxWidth: .infinity, alignment: .leading)
                        Text("ORDERS").font(.system(size: 9, weight: .bold)).tracking(0.6)
                            .foregroundStyle(DS.textTertiary).frame(width: 64, alignment: .trailing)
                        Text("ORDER VALUE").font(.system(size: 9, weight: .bold)).tracking(0.6)
                            .foregroundStyle(DS.textTertiary).frame(width: 110, alignment: .trailing)
                        Text("THROUGH CHECKOUT").font(.system(size: 9, weight: .bold)).tracking(0.6)
                            .foregroundStyle(DS.textTertiary).frame(width: 120, alignment: .trailing)
                        Text("BAKERÏ FEES").font(.system(size: 9, weight: .bold)).tracking(0.6)
                            .foregroundStyle(DS.textTertiary).frame(width: 100, alignment: .trailing)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(DS.pageBg)

                    Divider()

                    ForEach(bakerSummary) { baker in
                        HStack(spacing: 0) {
                            Button { onNavigateToUser?(baker.id) } label: {
                                HStack(spacing: 5) {
                                    Text(baker.name)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(DS.textPrimary)
                                        .lineLimit(1)
                                    if onNavigateToUser != nil {
                                        Image(systemName: "arrow.right")
                                            .font(.system(size: 9, weight: .semibold))
                                            .foregroundStyle(DS.textTertiary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Text("\(baker.orderCount)")
                                .font(.system(size: 13, design: .monospaced))
                                .foregroundStyle(DS.textSecondary)
                                .frame(width: 64, alignment: .trailing)
                                .drill(orders("\(baker.name): orders", key: baker.id.uuidString))
                            Text(fmt(baker.totalGTV))
                                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                .foregroundStyle(DS.textPrimary)
                                .frame(width: 110, alignment: .trailing)
                                .drill(orders("\(baker.name): order value", key: baker.id.uuidString))
                            Text(fmt(baker.paidGTV))
                                .font(.system(size: 13, design: .monospaced))
                                .foregroundStyle(baker.paidGTV > 0 ? DS.success : DS.textTertiary)
                                .frame(width: 120, alignment: .trailing)
                                .drill(orders("\(baker.name): paid through Bakerï checkout", key: "\(baker.id.uuidString):checkout"))
                            let fees = feeLines.filter { $0.user_id == baker.id }
                            Text(fmt(fees.compactMap(\.value).reduce(0, +), decimals: 2))
                                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                .foregroundStyle(fees.isEmpty ? DS.textTertiary : DS.gold)
                                .frame(width: 100, alignment: .trailing)
                                .drill(.rows("\(baker.name): Bakerï fees — \(selectedRange.phrase)", fees,
                                             note: "Actual application fees from Stripe.", unit: .money, noun: ("payment", "payments")))
                        }
                        .padding(.horizontal, 16).padding(.vertical, 10)

                        Divider().padding(.leading, 16)
                    }

                    // Totals footer
                    HStack(spacing: 0) {
                        Text("TOTAL").font(.system(size: 10, weight: .bold)).tracking(0.4)
                            .foregroundStyle(DS.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
                        Text("\(allTimeOrders)")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(DS.textSecondary).frame(width: 64, alignment: .trailing)
                            .drill(orders("Orders"))
                        Text(fmt(allTimeGTV))
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(DS.textPrimary).frame(width: 110, alignment: .trailing)
                            .drill(orders("Order value"))
                        Text(fmt(allTimePaid))
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(DS.success).frame(width: 120, alignment: .trailing)
                            .drill(orders("Paid through Bakerï checkout", key: "checkout"))
                        Text(fmt(feeLines.compactMap(\.value).reduce(0, +), decimals: 2))
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(DS.gold).frame(width: 100, alignment: .trailing)
                            .drill(.rows("Bakerï fees — \(selectedRange.phrase)", feeLines,
                                         note: "Actual application fees from Stripe.", unit: .money, noun: ("payment", "payments")))
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(DS.pageBg.opacity(0.6))
                }
                .background(DS.cardBg)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DS.cardBorder))
                .scrollsHorizontally(minWidth: 660)
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Analytics").font(DS.display(30)).tracking(-0.7).foregroundStyle(DS.textPrimary)
                Text("Financial telemetry and growth metrics").font(.system(size: 13)).foregroundStyle(DS.textSecondary)
            }
            Spacer()
            AdminRangePicker(range: $selectedRange, customStart: $customStart, customEnd: $customEnd)
        }
    }

    // MARK: - Summary strip

    private var summaryStrip: some View {
        HStack(spacing: 14) {
            summaryTile("Order Value", value: fmt(totalGTV), sub: "incl. manual orders", color: DS.brand,
                        drill: orders("Order value (incl. manual)"))
            summaryTile("Bakerï Revenue", value: revenue.map { fmt($0.totals.revenue, decimals: 2) } ?? "—", sub: "actual, from Stripe", color: DS.gold,
                        drill: .revenue("Bakerï revenue — \(selectedRange.phrase)", "revenue", from: rangeBounds.start, to: rangeBounds.end))
            summaryTile("Orders", value: "\(totalOrders)", sub: "all orders", color: DS.info,
                        drill: orders("Orders"))
            summaryTile("New Users", value: "\(totalNewUsers)", sub: "completed sign-ups", color: DS.gold,
                        drill: .query("New users — \(selectedRange.phrase)", "users", from: rangeBounds.start, to: rangeBounds.end,
                                      note: "People who completed sign-up, by the date they signed up."))
            summaryTile("Avg Daily Order Value", value: fmt(avgDailyGTV), sub: "per day, incl. manual", color: DS.brand.opacity(0.7),
                        drill: orders("Orders", note: "Average daily order value = total of these orders ÷ \(filtered.count) days."))
        }
    }

    private func summaryTile(_ label: String, value: String, sub: String, color: Color, drill: DrillTarget) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label.uppercased())
                .font(.system(size: 9, weight: .bold)).tracking(0.8).foregroundStyle(DS.textTertiary)
            Text(value)
                .font(.system(size: 24, weight: .bold, design: .default)).foregroundStyle(DS.textPrimary)
            Text(sub).font(.system(size: 11)).foregroundStyle(DS.textSecondary)
            Rectangle().fill(color).frame(height: 3).clipShape(Capsule())
        }
        .cardStyle()
        .frame(maxWidth: .infinity)
        .drill(drill)
    }

    // MARK: - GTV chart

    private var gtvSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                SectionLabel(text: "Order Value (incl. manual)")
                if let peak = peakDay {
                    Text("Peak day: \(fmtDate(peak.date)) — \(fmt(peak.gtv))")
                        .font(.system(size: 12)).foregroundStyle(DS.textSecondary)
                        .drill(.query("Orders, \(fmtDate(peak.date))", "orders", from: drillDay(peak.date).from,
                                      to: drillDay(peak.date).to, unit: .money))
                }
            }
            Chart(filtered) { m in
                LineMark(x: .value("Date", m.date, unit: .day), y: .value("GTV", m.gtv))
                    .foregroundStyle(DS.brand)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
                AreaMark(x: .value("Date", m.date, unit: .day), y: .value("GTV", m.gtv))
                    .foregroundStyle(LinearGradient(
                        colors: [DS.brand.opacity(0.22), DS.brand.opacity(0.0)],
                        startPoint: .top, endPoint: .bottom))
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: xAxisStrideDays)) {
                    AxisGridLine().foregroundStyle(DS.cardBorder.opacity(0.5))
                    AxisValueLabel(format: .dateTime.month().day())
                        .font(.system(size: 10)).foregroundStyle(DS.textTertiary)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { v in
                    AxisGridLine().foregroundStyle(DS.cardBorder.opacity(0.5))
                    AxisValueLabel {
                        if let d = v.as(Double.self) {
                            Text("$\(Int(d))").font(.system(size: 10)).foregroundStyle(DS.textTertiary)
                        }
                    }
                }
            }
            .frame(height: 240)
            .chartDrill(Date.self) { d in
                let day = drillDay(d)
                return .query("Orders, \(drillDayTitle(d))", "orders", from: day.from, to: day.to, unit: .money)
            }
            .cardStyle()
        }
    }

    // MARK: - Revenue + orders row

    private var revenueAndOrdersRow: some View {
        // Revenue lives in PlatformRevenueCard (actual Stripe figures), not 5% of order value.
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(text: "Daily Order Count")
                Chart(filtered) { m in
                    BarMark(x: .value("Date", m.date, unit: .day), y: .value("Orders", m.orders))
                        .foregroundStyle(LinearGradient(
                            colors: [DS.info, DS.info.opacity(0.5)],
                            startPoint: .top, endPoint: .bottom))
                        .cornerRadius(3)
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: xAxisStrideDays)) {
                        AxisGridLine().foregroundStyle(DS.cardBorder.opacity(0.5))
                        AxisValueLabel(format: .dateTime.month().day())
                            .font(.system(size: 10)).foregroundStyle(DS.textTertiary)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { v in
                        AxisGridLine().foregroundStyle(DS.cardBorder.opacity(0.5))
                        AxisValueLabel {
                            if let i = v.as(Int.self) {
                                Text("\(i)").font(.system(size: 10)).foregroundStyle(DS.textTertiary)
                            }
                        }
                    }
                }
                .frame(height: 200)
                .chartDrill(Date.self) { d in
                    let day = drillDay(d)
                    return .query("Orders, \(drillDayTitle(d))", "orders", from: day.from, to: day.to, unit: .money)
                }
            }
            .cardStyle()
        }
    }

    // MARK: - Registration chart

    private var registrationSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "New Users (completed sign-ups)")
            Chart(filtered) { m in
                AreaMark(x: .value("Date", m.date, unit: .day), y: .value("Total", m.newUsers))
                    .foregroundStyle(LinearGradient(
                        colors: [DS.gold.opacity(0.3), DS.gold.opacity(0.0)],
                        startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Date", m.date, unit: .day), y: .value("Total", m.newUsers))
                    .foregroundStyle(DS.gold).lineStyle(StrokeStyle(lineWidth: 2.5))
                LineMark(x: .value("Date", m.date, unit: .day), y: .value("Bakers", m.newBakers))
                    .foregroundStyle(DS.brand).lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 3]))
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: xAxisStrideDays)) {
                    AxisGridLine().foregroundStyle(DS.cardBorder.opacity(0.5))
                    AxisValueLabel(format: .dateTime.month().day())
                        .font(.system(size: 10)).foregroundStyle(DS.textTertiary)
                }
            }
            .frame(height: 180)
            .chartDrill(Date.self) { d in
                let day = drillDay(d)
                return .query("New users, \(drillDayTitle(d))", "users", from: day.from, to: day.to)
            }
            .cardStyle()
        }
    }

    // MARK: - Helpers

    private func fmt(_ v: Double, decimals: Int = 0) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency; f.currencyCode = "CAD"; f.maximumFractionDigits = decimals
        return f.string(from: NSNumber(value: v)) ?? "$0"
    }

    private func fmtDate(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "MMM d"
        return f.string(from: d)
    }

    struct RangeKey: Equatable { let start: Date?; let end: Date }
}
