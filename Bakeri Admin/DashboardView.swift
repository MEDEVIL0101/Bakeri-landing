//
//  DashboardView.swift
//  Bakeri Admin
//
//  Module 1 — Network Telemetry & Analytics (The Pulse).
//  KPI ribbons, user segmentation, support health and activity charts — all
//  following the page's range picker. Online Now and Quick Access stay live.
//

import SwiftUI
import Charts

struct DashboardView: View {
    let stats: BakeriDashboardStats
    let isLoading: Bool
    let onRefresh: () -> Void
    var onGoToListings:    (() -> Void)? = nil
    var onGoToUsers:       (() -> Void)? = nil
    var onGoToSupport:     (() -> Void)? = nil
    var onGoToAnalytics:   (() -> Void)? = nil
    var onGoToCommissions: (() -> Void)? = nil

    @State private var range:       AdminDateRange = .thirtyDay
    @State private var customStart: Date = Calendar.current.date(byAdding: .day, value: -30, to: Date())!
    @State private var customEnd:   Date = Date()

    @State private var metrics:     [DailyMetric]       = []
    @State private var tickets:     [FeedbackTicket]    = []
    @State private var summary:     [BakerOrderSummary] = []
    @State private var revenue:     PlatformRevenue?
    @State private var prevRevenue: PlatformRevenue?
    @State private var revenueError: String?
    @State private var isLoadingRangeData = false
    @State private var reloadCount = 0

    // Wide enough for every preset plus its previous period (trend arrows), and All.
    private static let fetchWindowDays = 1100

    private var dateString: String {
        let f = DateFormatter()
        f.dateFormat = "EEEE, MMMM d, yyyy"
        return f.string(from: Date())
    }

    private var bounds: (start: Date?, end: Date) {
        range.bounds(customStart: customStart, customEnd: customEnd)
    }

    private var filteredMetrics: [DailyMetric] { metrics.within(bounds.start, bounds.end) }

    private var previousMetrics: [DailyMetric]? {
        guard let p = range.previousBounds(customStart: customStart, customEnd: customEnd) else { return nil }
        return metrics.within(p.start, p.end)
    }

    // Range totals
    private var rangeGTV:       Double { filteredMetrics.map(\.gtv).reduce(0, +) }
    private var rangeOrders:    Int    { filteredMetrics.map(\.orders).reduce(0, +) }
    private var rangeNewUsers:  Int    { filteredMetrics.map(\.newUsers).reduce(0, +) }
    private var rangeNewBakers: Int    { filteredMetrics.map(\.newBakers).reduce(0, +) }
    private var rangeAOV:       Double { rangeOrders > 0 ? rangeGTV / Double(rangeOrders) : 0 }
    private var revenueTrend: Double? {
        guard let now = revenue?.totals.revenue, let before = prevRevenue?.totals.revenue, before > 0 else { return nil }
        return (now - before) / before * 100
    }

    // All time: whole network. Otherwise: who joined in the range.
    private var segUsers:  Int { range == .allTime ? stats.totalUsers  : rangeNewUsers }
    private var segBakers: Int { range == .allTime ? stats.totalBakers : rangeNewBakers }
    private var segBuyers: Int { max(0, segUsers - segBakers) }

    private var rangeTickets: [FeedbackTicket] {
        let b = bounds
        return tickets.filter { t in
            guard let d = Self.parseISO(t.created_at) else { return false }
            if let start = b.start, d < start { return false }
            return d < b.end
        }
    }
    private var openTickets:      Int { rangeTickets.filter { $0.admin_status == nil || $0.admin_status == "open" }.count }
    private var resolvedTickets:  Int { rangeTickets.filter { $0.admin_status == "resolved" || $0.admin_status == "archived" }.count }
    private var escalatedTickets: Int { rangeTickets.filter { $0.admin_status == "escalated" }.count }
    private var ticketsByCategory: [String: Int] {
        rangeTickets.reduce(into: [:]) { $0[$1.category, default: 0] += 1 }
    }

    /// % change vs the previous equally long period; nil for all time or when there's nothing to compare.
    private func trend(_ value: ([DailyMetric]) -> Double) -> Double? {
        guard let prev = previousMetrics else { return nil }
        let before = value(prev)
        guard before > 0 else { return nil }
        return (value(filteredMetrics) - before) / before * 100
    }

    private var xAxisStrideDays: Int {
        let n = filteredMetrics.count
        if n <= 10  { return 1 }
        if n <= 45  { return 5 }
        if n <= 100 { return 14 }
        if n <= 200 { return 30 }
        return 60
    }

    var body: some View {
        ZStack {
            DS.pageBg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    pageHeader
                    OnlineNowCard(onOpenUser: onGoToUsers.map { go in { _ in go() } })
                    kpiRibbon
                    PlatformRevenueCard(revenue: revenue, isLoading: isLoadingRangeData,
                                        error: revenueError, rangePhrase: range.phrase)
                    Divider().foregroundStyle(DS.cardBorder.opacity(0.7))
                    userSegmentationCard
                    Divider().foregroundStyle(DS.cardBorder.opacity(0.7))
                    supportHealthSection
                    Divider().foregroundStyle(DS.cardBorder.opacity(0.7))
                    networkChartSection
                    Divider().foregroundStyle(DS.cardBorder.opacity(0.7))
                    quickActionsSection
                }
                .padding(32)
            }
        }
        .task(id: reloadCount) {
            async let m = SupabaseAdminService.shared.fetchDailyMetrics(days: Self.fetchWindowDays)
            async let t = SupabaseAdminService.shared.fetchFeedback()
            metrics = (try? await m) ?? []
            tickets = (try? await t) ?? []
        }
        .task(id: SummaryKey(start: bounds.start, end: bounds.end, reload: reloadCount)) {
            isLoadingRangeData = true
            let b = bounds
            let p = range.previousBounds(customStart: customStart, customEnd: customEnd)
            async let rows = SupabaseAdminService.shared.fetchPlatformSummary(from: b.start, to: b.end)
            async let rev  = SupabaseAdminService.shared.fetchPlatformRevenue(from: b.start, to: b.end)
            async let prev: PlatformRevenue? = {
                guard let p else { return nil }
                return try? await SupabaseAdminService.shared.fetchPlatformRevenue(from: p.start, to: p.end)
            }()
            let summaryRows = (try? await rows) ?? []
            var revResult: PlatformRevenue?
            var revError: String?
            do { revResult = try await rev } catch { revError = error.localizedDescription }
            let prevResult = await prev
            guard !Task.isCancelled else { return }
            summary      = summaryRows
            revenue      = revResult
            revenueError = revError
            prevRevenue  = prevResult
            isLoadingRangeData = false
        }
    }

    private struct SummaryKey: Equatable { let start: Date?; let end: Date; let reload: Int }

    private static func parseISO(_ s: String) -> Date? {
        let full = ISO8601DateFormatter(); full.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return full.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }

    // MARK: - Page header

    private var pageHeader: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Text("Command Centre")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(DS.textPrimary)
                    LiveIndicator()
                }
                HStack(spacing: 5) {
                    Image(systemName: "calendar")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DS.textTertiary)
                    Text(dateString)
                        .font(.system(size: 13))
                        .foregroundStyle(DS.textSecondary)
                }
            }
            Spacer()
            AdminRangePicker(range: $range, customStart: $customStart, customEnd: $customEnd)
            Button { onRefresh(); reloadCount += 1 } label: {
                HStack(spacing: 6) {
                    if isLoading || isLoadingRangeData {
                        ProgressView().scaleEffect(0.65).frame(width: 12, height: 12)
                    } else {
                        Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .medium))
                    }
                    Text("Refresh").font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(DS.textSecondary)
                .padding(.horizontal, 16).padding(.vertical, 9)
                .background(DS.cardBg)
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(DS.cardBorder, lineWidth: 1))
                .shadow(color: .black.opacity(0.04), radius: 4, x: 0, y: 1)
            }
            .buttonStyle(.plain)
            .disabled(isLoading)
        }
    }

    // MARK: - KPI ribbon (5 stat cards)

    private var kpiRibbon: some View {
        HStack(spacing: 14) {
            KPICard(
                title: range == .allTime ? "Network Users" : "New Users",
                value: "\(segUsers)",
                subtitle: range == .allTime
                    ? "+\(metrics.suffix(1).map(\.newUsers).reduce(0, +)) today · +\(metrics.suffix(7).map(\.newUsers).reduce(0, +)) this week"
                    : "\(range.phrase) · \(stats.totalUsers) total",
                icon: "person.2.fill",
                iconColor: DS.brand,
                trend: trend { Double($0.map(\.newUsers).reduce(0, +)) },
                action: onGoToUsers
            )
            KPICard(
                title: "GTV",
                value: formatCurrency(rangeGTV),
                subtitle: "Order value · \(range.phrase)",
                icon: "arrow.left.arrow.right.circle.fill",
                iconColor: DS.success,
                trend: trend { $0.map(\.gtv).reduce(0, +) },
                action: onGoToAnalytics
            )
            KPICard(
                title: "Bakerï Revenue",
                value: revenue.map { formatCurrency($0.totals.revenue, decimals: 2) } ?? "—",
                subtitle: revenue.map { "Fees \(formatCurrency($0.totals.netFees, decimals: 2)) · Plans \(formatCurrency($0.totals.netSubscriptions, decimals: 2))" }
                    ?? "Actual, from Stripe",
                icon: "dollarsign.circle.fill",
                iconColor: DS.gold,
                trend: revenueTrend,
                action: onGoToAnalytics
            )
            KPICard(
                title: "Avg. Order Value",
                value: formatCurrency(rangeAOV),
                subtitle: "\(rangeOrders) orders · \(range.phrase)",
                icon: "cart.fill",
                iconColor: DS.info,
                trend: trend { ms in
                    let o = ms.map(\.orders).reduce(0, +)
                    return o > 0 ? ms.map(\.gtv).reduce(0, +) / Double(o) : 0
                },
                action: onGoToAnalytics
            )
            KPICard(
                title: "Support Tickets",
                value: "\(rangeTickets.count)",
                subtitle: "\(openTickets) open · \(resolvedTickets) resolved · \(range.phrase)",
                icon: "bubble.left.and.bubble.right.fill",
                iconColor: openTickets > 5 ? DS.danger : DS.warning,
                trend: nil,
                action: onGoToSupport
            )
        }
    }

    // MARK: - User segmentation

    private var userSegmentationCard: some View {
        VStack(alignment: .leading, spacing: 20) {
            SectionLabel(text: "User Segmentation")

            HStack(spacing: 32) {
                // Total users hero
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(segUsers)")
                        .font(.system(size: 52, weight: .bold, design: .rounded))
                        .foregroundStyle(DS.textPrimary)
                    Text(range == .allTime ? "Total Network Users" : "New users · \(range.phrase)")
                        .font(.system(size: 13))
                        .foregroundStyle(DS.textSecondary)
                }

                Divider().frame(height: 80)

                // Baker segment
                segmentBlock(
                    label: "Bakers", count: segBakers,
                    pct: segUsers > 0 ? Double(segBakers) / Double(segUsers) : 0,
                    color: DS.brand, icon: "oven.fill", action: onGoToUsers
                )

                // Buyer segment
                segmentBlock(
                    label: "Buyers", count: segBuyers,
                    pct: segUsers > 0 ? Double(segBuyers) / Double(segUsers) : 0,
                    color: DS.info, icon: "cart.fill", action: onGoToUsers
                )

                Divider().frame(height: 80)

                // Ratio bar
                VStack(alignment: .leading, spacing: 8) {
                    Text("Baker : Buyer Ratio").font(.system(size: 11, weight: .medium)).foregroundStyle(DS.textSecondary)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 4).fill(DS.info.opacity(0.2)).frame(height: 12)
                            RoundedRectangle(cornerRadius: 4)
                                .fill(LinearGradient(colors: [DS.brand, DS.brand.opacity(0.7)],
                                                     startPoint: .leading, endPoint: .trailing))
                                .frame(width: segUsers > 0 ? geo.size.width * CGFloat(segBakers) / CGFloat(segUsers) : 0,
                                       height: 12)
                        }
                    }
                    .frame(height: 12)
                    .frame(maxWidth: 240)
                    Text(segBakers > 0
                         ? "1:\(String(format: "%.1f", Double(segBuyers) / Double(max(segBakers, 1)))) baker-to-buyer"
                         : "—")
                    .font(.system(size: 11)).foregroundStyle(DS.textTertiary)
                }
            }
            .cardStyle()
        }
    }

    private func segmentBlock(label: String, count: Int, pct: Double, color: Color, icon: String, action: (() -> Void)? = nil) -> some View {
        let block = VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 13)).foregroundStyle(color)
                Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(DS.textSecondary)
                if action != nil {
                    Image(systemName: "arrow.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(DS.textTertiary)
                }
            }
            Text("\(count)")
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundStyle(DS.textPrimary)
            Text(String(format: range == .allTime ? "%.1f%% of network" : "%.1f%% of new users", pct * 100))
                .font(.system(size: 11)).foregroundStyle(DS.textTertiary)
        }
        return Group {
            if let action {
                Button(action: action) { block }.buttonStyle(.plain)
            } else {
                block
            }
        }
    }

    // MARK: - Support health

    private var supportHealthSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            SectionLabel(text: "Support Health")

            HStack(alignment: .top, spacing: 14) {
                // Status breakdown
                VStack(alignment: .leading, spacing: 14) {
                    Text("Ticket Status")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(DS.textSecondary)

                    let total = max(1, openTickets + resolvedTickets + escalatedTickets)
                    let statusItems: [(String, Int, Color)] = [
                        ("Open",      openTickets,      DS.danger),
                        ("Escalated", escalatedTickets, Color(red: 180/255, green: 80/255, blue: 220/255)),
                        ("Resolved",  resolvedTickets,  DS.success),
                    ]
                    VStack(spacing: 8) {
                        ForEach(statusItems, id: \.0) { label, count, color in
                            Button { onGoToSupport?() } label: {
                                HStack(spacing: 10) {
                                    Circle().fill(color).frame(width: 8, height: 8)
                                    Text(label).font(.system(size: 12)).foregroundStyle(DS.textSecondary)
                                    Spacer()
                                    Text("\(count)").font(.system(size: 12, weight: .semibold)).foregroundStyle(DS.textPrimary)
                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            RoundedRectangle(cornerRadius: 2).fill(DS.cardBorder).frame(height: 4)
                                            RoundedRectangle(cornerRadius: 2).fill(color)
                                                .frame(width: geo.size.width * CGFloat(count) / CGFloat(total), height: 4)
                                        }
                                    }
                                    .frame(width: 80, height: 4)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .cardStyle()
                .frame(maxWidth: .infinity)

                // Category breakdown
                VStack(alignment: .leading, spacing: 14) {
                    Text("By Category")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(DS.textSecondary)

                    if ticketsByCategory.isEmpty {
                        Text("No tickets in this range").font(.system(size: 12)).foregroundStyle(DS.textTertiary)
                    } else {
                        let sorted = ticketsByCategory.sorted { $0.value > $1.value }
                        let catTotal = max(1, sorted.map(\.value).reduce(0, +))
                        VStack(spacing: 8) {
                            ForEach(sorted.prefix(5), id: \.key) { cat, count in
                                Button { onGoToSupport?() } label: {
                                    HStack(spacing: 8) {
                                        Text(cat.replacingOccurrences(of: "_", with: " ").capitalized)
                                            .font(.system(size: 12)).foregroundStyle(DS.textSecondary)
                                            .frame(width: 90, alignment: .leading)
                                        GeometryReader { geo in
                                            ZStack(alignment: .leading) {
                                                RoundedRectangle(cornerRadius: 2).fill(DS.cardBorder).frame(height: 4)
                                                RoundedRectangle(cornerRadius: 2).fill(DS.brand)
                                                    .frame(width: geo.size.width * CGFloat(count) / CGFloat(catTotal), height: 4)
                                            }
                                        }
                                        .frame(height: 4)
                                        Text("\(count)").font(.system(size: 11, weight: .medium)).foregroundStyle(DS.textTertiary)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .cardStyle()
                .frame(maxWidth: .infinity)

                // Health score card
                VStack(alignment: .leading, spacing: 14) {
                    Text("Queue Health")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(DS.textSecondary)

                    let total2 = openTickets + resolvedTickets + escalatedTickets
                    let resolvedPct = total2 > 0 ? Double(resolvedTickets) / Double(total2) : 1.0
                    let healthColor: Color = escalatedTickets > 0 ? DS.danger
                                          : openTickets > 5       ? DS.warning : DS.success
                    let healthLabel = escalatedTickets > 0 ? "Needs Attention"
                                    : openTickets > 5      ? "Busy"           : "Healthy"

                    VStack(spacing: 12) {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle().stroke(DS.cardBorder, lineWidth: 6).frame(width: 64, height: 64)
                                Circle()
                                    .trim(from: 0, to: resolvedPct)
                                    .stroke(healthColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                                    .frame(width: 64, height: 64)
                                Text("\(Int(resolvedPct * 100))%")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(DS.textPrimary)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(healthLabel)
                                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(healthColor)
                                Text("resolution rate").font(.system(size: 11)).foregroundStyle(DS.textTertiary)
                                if escalatedTickets > 0 {
                                    Text("\(escalatedTickets) escalated")
                                        .font(.system(size: 11, weight: .medium)).foregroundStyle(DS.danger)
                                }
                            }
                        }
                        Button { onGoToSupport?() } label: {
                            HStack(spacing: 5) {
                                Text("Open Queue").font(.system(size: 12, weight: .medium))
                                Image(systemName: "arrow.right").font(.system(size: 10))
                            }
                            .foregroundStyle(DS.brand)
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(DS.brand.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .cardStyle()
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - Network chart

    private var networkChartSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            SectionLabel(text: "Network Activity — \(range.phrase.capitalized)")

            HStack(alignment: .top, spacing: 14) {
                // GTV line chart
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Gross Transaction Volume")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(DS.textSecondary)
                        Text(formatCurrency(filteredMetrics.map(\.gtv).reduce(0, +)))
                            .font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(DS.textPrimary)
                    }
                    Chart(filteredMetrics) { m in
                        LineMark(
                            x: .value("Date", m.date, unit: .day),
                            y: .value("GTV", m.gtv)
                        )
                        .foregroundStyle(DS.brand)
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                        AreaMark(
                            x: .value("Date", m.date, unit: .day),
                            y: .value("GTV", m.gtv)
                        )
                        .foregroundStyle(
                            LinearGradient(colors: [DS.brand.opacity(0.25), DS.brand.opacity(0.0)],
                                           startPoint: .top, endPoint: .bottom)
                        )
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .day, count: xAxisStrideDays)) { _ in
                            AxisGridLine().foregroundStyle(DS.cardBorder.opacity(0.5))
                            AxisValueLabel(format: .dateTime.month().day(), centered: false)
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
                    .frame(height: 200)
                }
                .cardStyle()
                .frame(maxWidth: .infinity)

                // Orders bar chart
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Order Volume")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(DS.textSecondary)
                        Text("\(filteredMetrics.map(\.orders).reduce(0, +)) orders")
                            .font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(DS.textPrimary)
                    }
                    Chart(filteredMetrics) { m in
                        BarMark(
                            x: .value("Date", m.date, unit: .day),
                            y: .value("Orders", m.orders)
                        )
                        .foregroundStyle(
                            LinearGradient(colors: [DS.success, DS.success.opacity(0.6)],
                                           startPoint: .top, endPoint: .bottom)
                        )
                        .cornerRadius(3)
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .day, count: xAxisStrideDays)) { _ in
                            AxisGridLine().foregroundStyle(DS.cardBorder.opacity(0.5))
                            AxisValueLabel(format: .dateTime.month().day(), centered: false)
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
                }
                .cardStyle()
                .frame(maxWidth: .infinity)

                // New users sparkline
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("New Registrations")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(DS.textSecondary)
                        Text("\(filteredMetrics.map(\.newUsers).reduce(0, +)) users")
                            .font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(DS.textPrimary)
                    }
                    Chart(filteredMetrics) { m in
                        AreaMark(
                            x: .value("Date", m.date, unit: .day),
                            y: .value("Users", m.newUsers)
                        )
                        .foregroundStyle(
                            LinearGradient(colors: [DS.info.opacity(0.5), DS.info.opacity(0.05)],
                                           startPoint: .top, endPoint: .bottom)
                        )
                        LineMark(
                            x: .value("Date", m.date, unit: .day),
                            y: .value("Users", m.newUsers)
                        )
                        .foregroundStyle(DS.info)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                        LineMark(
                            x: .value("Date", m.date, unit: .day),
                            y: .value("Bakers", m.newBakers)
                        )
                        .foregroundStyle(DS.brand)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .day, count: xAxisStrideDays)) { _ in
                            AxisGridLine().foregroundStyle(DS.cardBorder.opacity(0.5))
                            AxisValueLabel(format: .dateTime.month().day(), centered: false)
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
                    HStack(spacing: 12) {
                        legendDot(DS.info, "All Users")
                        legendDot(DS.brand, "Bakers")
                    }
                }
                .cardStyle()
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func legendDot(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).font(.system(size: 10)).foregroundStyle(DS.textTertiary)
        }
    }

    // MARK: - Quick actions

    private var quickActionsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionLabel(text: "Quick Access")
            HStack(spacing: 14) {
                quickTile(icon: "bolt.fill", title: "Ready Now",
                          subtitle: "\(stats.readyNowListings) active listings",
                          color: DS.success, action: { onGoToListings?() })
                quickTile(icon: "person.2.fill", title: "All Users",
                          subtitle: "\(stats.totalBakers) bakers · \(stats.totalBuyers) buyers",
                          color: DS.brand, action: { onGoToUsers?() })
                quickTile(icon: "bubble.left.and.bubble.right.fill", title: "Support Queue",
                          subtitle: "\(stats.openTickets) open tickets",
                          color: stats.openTickets > 3 ? DS.danger : DS.warning,
                          action: { onGoToSupport?() })
                quickTile(icon: "paintbrush.pointed.fill", title: "Commissions",
                          subtitle: "\(stats.customListings) active pipelines",
                          color: DS.gold, action: { onGoToCommissions?() })
            }
        }
    }

    private func quickTile(icon: String, title: String, subtitle: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(color.opacity(0.10))
                        .frame(width: 40, height: 40)
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(color)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(DS.textPrimary)
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(DS.textSecondary)
                }
                Spacer()
                HStack {
                    Spacer()
                    Image(systemName: "arrow.right").font(.system(size: 11, weight: .medium)).foregroundStyle(color)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 130)
            .background(DS.cardBg)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(DS.cardBorder, lineWidth: 1))
            .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 2)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Helpers

    private func formatCurrency(_ v: Double, decimals: Int = 0) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "CAD"
        f.maximumFractionDigits = decimals
        return f.string(from: NSNumber(value: v)) ?? "$0"
    }
}
