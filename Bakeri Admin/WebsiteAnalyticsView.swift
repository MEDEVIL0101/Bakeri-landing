//
//  WebsiteAnalyticsView.swift
//  Bakeri Admin
//
//  Traffic to bakeriapp.com — first-party, no third-party analytics service.
//  The site's /assets/site-analytics.js and the web app's sign-up funnel log
//  to site_events; admin_site_stats() (migration 20261031000001) rolls it up.
//

import SwiftUI
import Charts

// MARK: - Model

struct SiteStats: Decodable {
    struct Totals: Decodable {
        var visitors = 0, views = 0, sessions = 0
        var bounceRate = 0.0, avgSessionSeconds = 0.0, pagesPerSession = 0.0
        var ctaClicks = 0, signupForms = 0, signupViews = 0, signups = 0, checkouts = 0
        var newAccounts = 0, trialsStarted = 0, payingNow = 0, trialingNow = 0

        enum CodingKeys: String, CodingKey {
            case visitors, views, sessions, signups, checkouts
            case bounceRate = "bounce_rate", avgSessionSeconds = "avg_session_seconds"
            case pagesPerSession = "pages_per_session", ctaClicks = "cta_clicks"
            case signupForms = "signup_forms", signupViews = "signup_views"
            case newAccounts = "new_accounts", trialsStarted = "trials_started"
            case payingNow = "paying_now", trialingNow = "trialing_now"
        }
    }
    struct Previous: Decodable { var visitors = 0, views = 0, signups = 0 }
    struct Day: Decodable, Identifiable {
        var day: String; var views: Int; var visitors: Int; var signups: Int
        var id: String { day }
        var date: Date { SiteStats.dayParser.date(from: day) ?? Date() }
    }
    struct Hour: Decodable, Identifiable { var hour: Int; var views: Int; var id: Int { hour } }
    struct Page: Decodable, Identifiable { var path: String; var views: Int; var visitors: Int; var id: String { path } }
    struct Landing: Decodable, Identifiable {
        var path: String; var sessions: Int; var bounceRate: Double
        var id: String { path }
        enum CodingKeys: String, CodingKey { case path, sessions, bounceRate = "bounce_rate" }
    }
    struct Source: Decodable, Identifiable { var source: String; var visitors: Int; var signups: Int; var id: String { source } }
    struct Referrer: Decodable, Identifiable { var host: String; var visitors: Int; var id: String { host } }
    struct Campaign: Decodable, Identifiable {
        var campaign: String; var source: String?; var medium: String?; var visitors: Int; var signups: Int
        var id: String { campaign + (source ?? "") + (medium ?? "") }
    }
    struct Code: Decodable, Identifiable { var code: String; var visitors: Int; var signups: Int; var id: String { code } }
    struct CTA: Decodable, Identifiable { var label: String; var path: String; var clicks: Int; var id: String { label + path } }
    struct Scroll: Decodable { var path: String; var depth: String; var visitors: Int }
    struct Named: Decodable, Identifiable { var name: String; var visitors: Int; var id: String { name } }

    var totals = Totals()
    var previous = Previous()
    var liveVisitors = 0
    var byDay: [Day] = []
    var byHour: [Hour] = []
    var pages: [Page] = []
    var landing: [Landing] = []
    var sources: [Source] = []
    var referrers: [Referrer] = []
    var campaigns: [Campaign] = []
    var referralCodes: [Code] = []
    var ctas: [CTA] = []
    var scroll: [Scroll] = []
    var devices: [Named] = []
    var browsers: [Named] = []
    var os: [Named] = []
    var countries: [Named] = []

    enum CodingKeys: String, CodingKey {
        case totals, previous, pages, landing, sources, referrers, campaigns, ctas, scroll, devices, browsers, os, countries
        case liveVisitors = "live_visitors", byDay = "by_day", byHour = "by_hour", referralCodes = "referral_codes"
    }

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        totals        = (try? c.decode(Totals.self, forKey: .totals)) ?? Totals()
        previous      = (try? c.decode(Previous.self, forKey: .previous)) ?? Previous()
        liveVisitors  = (try? c.decode(Int.self, forKey: .liveVisitors)) ?? 0
        byDay         = (try? c.decode([Day].self, forKey: .byDay)) ?? []
        byHour        = (try? c.decode([Hour].self, forKey: .byHour)) ?? []
        pages         = (try? c.decode([Page].self, forKey: .pages)) ?? []
        landing       = (try? c.decode([Landing].self, forKey: .landing)) ?? []
        sources       = (try? c.decode([Source].self, forKey: .sources)) ?? []
        referrers     = (try? c.decode([Referrer].self, forKey: .referrers)) ?? []
        campaigns     = (try? c.decode([Campaign].self, forKey: .campaigns)) ?? []
        referralCodes = (try? c.decode([Code].self, forKey: .referralCodes)) ?? []
        ctas          = (try? c.decode([CTA].self, forKey: .ctas)) ?? []
        scroll        = (try? c.decode([Scroll].self, forKey: .scroll)) ?? []
        devices       = (try? c.decode([Named].self, forKey: .devices)) ?? []
        browsers      = (try? c.decode([Named].self, forKey: .browsers)) ?? []
        os            = (try? c.decode([Named].self, forKey: .os)) ?? []
        countries     = (try? c.decode([Named].self, forKey: .countries)) ?? []
    }

    static let dayParser: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()
}

// MARK: - View

struct WebsiteAnalyticsView: View {
    enum Range: String, CaseIterable, Identifiable {
        case today = "Today", sevenDay = "7 Days", thirtyDay = "30 Days", ninetyDay = "90 Days", year = "12 Months"
        var id: String { rawValue }
        var days: Int {
            switch self { case .today: 0; case .sevenDay: 6; case .thirtyDay: 29; case .ninetyDay: 89; case .year: 364 }
        }
    }

    @State private var range: Range = .thirtyDay
    @State private var stats = SiteStats()
    @State private var isLoading = true
    @State private var error: String?
    @State private var lastUpdated: Date?
    @State private var promotions: [SitePromotion] = []
    @State private var selectedDay: Date?

    private let refresh = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            DS.pageBg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    PlanSaleCard()
                    LiveVisitorsCard()
                    if let error {
                        Text(error).font(.system(size: 12)).foregroundStyle(DS.danger)
                            .frame(maxWidth: .infinity, alignment: .leading).cardStyle(padding: 14)
                    }
                    if isLoading && lastUpdated == nil {
                        HStack { Spacer(); ProgressView(); Spacer() }.padding(.top, 80)
                    } else {
                        kpis
                        trafficChart
                        PromotionsCard(promotions: promotions) { Task { await load() } }
                        funnel
                        HStack(alignment: .top, spacing: 16) {
                            table("Top pages", cols: ["PAGE", "VIEWS", "VISITORS"],
                                  rows: stats.pages.map { [pageName($0.path), "\($0.views)", "\($0.visitors)"] })
                            table("Landing pages", cols: ["PAGE", "SESSIONS", "BOUNCE"],
                                  rows: stats.landing.map { [pageName($0.path), "\($0.sessions)", pct($0.bounceRate)] })
                        }
                        HStack(alignment: .top, spacing: 16) {
                            table("Sources", cols: ["SOURCE", "VISITORS", "SIGN-UPS"],
                                  rows: stats.sources.map { [$0.source.capitalized, "\($0.visitors)", "\($0.signups)"] })
                            table("Referring sites", cols: ["SITE", "VISITORS"],
                                  rows: stats.referrers.map { [$0.host, "\($0.visitors)"] })
                        }
                        HStack(alignment: .top, spacing: 16) {
                            table("Campaigns (UTM)", cols: ["CAMPAIGN", "SOURCE / MEDIUM", "VISITORS", "SIGN-UPS"],
                                  rows: stats.campaigns.map { [$0.campaign, [$0.source, $0.medium].compactMap { $0 }.joined(separator: " / "), "\($0.visitors)", "\($0.signups)"] },
                                  empty: "Add ?utm_source=…&utm_campaign=… to links you share to see them here.")
                            table("Referral codes", cols: ["CODE", "VISITORS", "SIGN-UPS"],
                                  rows: stats.referralCodes.map { [$0.code, "\($0.visitors)", "\($0.signups)"] },
                                  empty: "Visits that arrive with a ?ref= referral link.")
                        }
                        HStack(alignment: .top, spacing: 16) {
                            table("Button clicks", cols: ["BUTTON", "PAGE", "CLICKS"],
                                  rows: stats.ctas.map { [$0.label, pageName($0.path), "\($0.clicks)"] })
                            scrollDepth
                        }
                        HStack(alignment: .top, spacing: 16) {
                            breakdown("Devices", stats.devices)
                            breakdown("Browsers", stats.browsers)
                            breakdown("Operating systems", stats.os)
                            breakdown("Countries", stats.countries.map { .init(name: countryName($0.name), visitors: $0.visitors) })
                        }
                        hourChart
                        Text("Bots and crawlers are filtered out. No cookies: returning visitors are recognised by a random browser id, except visitors in the EU/UK, who are counted once per day. Add ?notrack=1 to a URL to browse without being counted.")
                            .font(.system(size: 11)).foregroundStyle(DS.textTertiary)
                    }
                }
                .padding(32)
            }
        }
        .task(id: range) { await load() }
        .onReceive(refresh) { _ in Task { await load() } }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    Text("Website").font(DS.display(30)).tracking(-0.7).foregroundStyle(DS.textPrimary)
                    LiveIndicator()
                    Text("\(stats.liveVisitors) on the site now")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(DS.textSecondary)
                }
                Text(lastUpdated.map { "bakeriapp.com traffic · updated \($0.formatted(date: .omitted, time: .shortened))" } ?? "bakeriapp.com traffic")
                    .font(.system(size: 12)).foregroundStyle(DS.textTertiary)
            }
            Spacer()
            Picker("", selection: $range) {
                ForEach(Range.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(width: 420)
            Button { Task { await load() } } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless)
                .padding(.leading, 8)
        }
    }

    // MARK: KPIs

    private var kpis: some View {
        let t = stats.totals
        return VStack(spacing: 14) {
            HStack(spacing: 14) {
                KPICard(title: "Visitors", value: "\(t.visitors)", subtitle: "unique people",
                        icon: "person.2.fill", iconColor: DS.brand, trend: trend(t.visitors, stats.previous.visitors))
                KPICard(title: "Page views", value: "\(t.views)", subtitle: String(format: "%.1f pages per visit", t.pagesPerSession),
                        icon: "doc.text.fill", iconColor: DS.info, trend: trend(t.views, stats.previous.views))
                KPICard(title: "Bounce rate", value: pct(t.bounceRate), subtitle: "left after one page",
                        icon: "arrow.uturn.left", iconColor: DS.warning)
                KPICard(title: "Visit length", value: duration(t.avgSessionSeconds), subtitle: "average, multi-page visits",
                        icon: "clock.fill", iconColor: DS.gold)
            }
            HStack(spacing: 14) {
                KPICard(title: "Sign-ups", value: "\(t.signups)", subtitle: "accounts started on the web",
                        icon: "person.badge.plus", iconColor: DS.success, trend: trend(t.signups, stats.previous.signups))
                KPICard(title: "Conversion", value: t.visitors == 0 ? "–" : pct(100.0 * Double(t.signups) / Double(t.visitors)),
                        subtitle: "visitors who signed up", icon: "target", iconColor: DS.success)
                KPICard(title: "Trials started", value: "\(t.trialsStarted)", subtitle: "\(t.trialingNow) on a trial right now",
                        icon: "sparkles", iconColor: DS.brand)
                KPICard(title: "Paying plans", value: "\(t.payingNow)", subtitle: "active subscriptions now",
                        icon: "creditcard.fill", iconColor: DS.brandDark)
            }
        }
    }

    // MARK: Charts

    private var trafficChart: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                SectionLabel(text: "Traffic")
                Spacer()
                if !stats.byDay.isEmpty {
                    Text("Click a day to see where its visitors came from and what was running")
                        .font(.system(size: 11)).foregroundStyle(DS.textTertiary)
                }
            }
            if stats.byDay.isEmpty {
                emptyNote("No visits in this range yet.")
            } else {
                let cal = Calendar.current
                let domainStart = cal.startOfDay(for: stats.byDay.first!.date)
                let domainEnd = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: stats.byDay.last!.date))!
                let top = Double(max(stats.byDay.map(\.views).max() ?? 1, 1))
                // Promotions draw as labelled lanes above the lines (one per
                // promotion, covering the days it ran) plus a faint band behind them.
                let lane = top * 0.09
                let lanes = Array(promotions.enumerated())
                let ceiling = top * 1.08 + lane * Double(lanes.count)
                Chart {
                    ForEach(lanes, id: \.element.id) { i, p in
                        let x0 = max(cal.startOfDay(for: p.starts), domainStart)
                        let x1 = min(cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: p.ends ?? Date()))!, domainEnd)
                        if x1 > x0 {
                            RectangleMark(xStart: .value("Start", x0), xEnd: .value("End", x1),
                                          yStart: .value("Lo", 0), yEnd: .value("Hi", top * 1.04))
                                .foregroundStyle(p.color.opacity(0.06))
                            let y0 = top * 1.08 + lane * Double(i)
                            RectangleMark(xStart: .value("Start", x0), xEnd: .value("End", x1),
                                          yStart: .value("Lo", y0), yEnd: .value("Hi", y0 + lane * 0.8))
                                .foregroundStyle(p.color.opacity(0.85))
                                .cornerRadius(3)
                                // Name beside the bar (toward the open side of the graph).
                                .annotation(position: x1 > domainStart.addingTimeInterval(domainEnd.timeIntervalSince(domainStart) / 2) ? .leading : .trailing,
                                            alignment: .center, spacing: 4) {
                                    Text(p.name).font(.system(size: 9, weight: .semibold)).foregroundStyle(p.color)
                                        .lineLimit(1).fixedSize()
                                }
                        }
                    }
                    ForEach(stats.byDay) { d in
                        AreaMark(x: .value("Day", d.date, unit: .day), y: .value("Views", d.views))
                            .foregroundStyle(DS.brand.opacity(0.12))
                            .interpolationMethod(.catmullRom)
                        LineMark(x: .value("Day", d.date, unit: .day), y: .value("Views", d.views), series: .value("Series", "Page views"))
                            .foregroundStyle(DS.brand.opacity(0.45))
                            .interpolationMethod(.catmullRom)
                        LineMark(x: .value("Day", d.date, unit: .day), y: .value("Visitors", d.visitors), series: .value("Series", "Visitors"))
                            .foregroundStyle(DS.brand)
                            .lineStyle(StrokeStyle(lineWidth: 2.5))
                            .interpolationMethod(.catmullRom)
                        if d.signups > 0 {
                            PointMark(x: .value("Day", d.date, unit: .day), y: .value("Visitors", d.visitors))
                                .foregroundStyle(DS.success)
                                .symbolSize(60)
                                .annotation(position: .top) {
                                    Text("\(d.signups)").font(.system(size: 9, weight: .bold)).foregroundStyle(DS.success)
                                }
                        }
                    }
                    if let selectedDay {
                        RuleMark(x: .value("Day", selectedDay, unit: .day))
                            .foregroundStyle(DS.ink.opacity(0.5))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                }
                .chartXScale(domain: domainStart...domainEnd)
                .chartYScale(domain: 0...ceiling)
                .chartYAxis {
                    AxisMarks(values: .automatic(desiredCount: 4, roundLowerBound: true, roundUpperBound: false)) { v in
                        if let n = v.as(Double.self), n <= top * 1.04 {
                            AxisGridLine(); AxisValueLabel()
                        }
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { g in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onTapGesture { location in
                                guard let plot = proxy.plotFrame else { return }
                                let x = location.x - g[plot].origin.x
                                if let d: Date = proxy.value(atX: x) {
                                    let day = cal.startOfDay(for: d)
                                    selectedDay = selectedDay == day ? nil : day
                                }
                            }
                    }
                }
                .frame(height: 240 + CGFloat(lanes.count) * 16)
                HStack(spacing: 16) {
                    legend(DS.brand, "Visitors")
                    legend(DS.brand.opacity(0.45), "Page views")
                    legend(DS.success, "Day with sign-ups (count above)")
                    if !promotions.isEmpty { legend(DS.tan, "Bars on top: promotions running") }
                }
                if let selectedDay {
                    SiteDayPanel(day: selectedDay) { self.selectedDay = nil }
                }
            }
        }
        .cardStyle()
    }

    private var hourChart: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionLabel(text: "When people visit (hour of day, Toronto time)")
            // Every hour 0–23 (missing hours = 0) on a category axis, so the
            // bars draw whatever the range (a numeric axis left them invisible).
            let views = Dictionary(stats.byHour.map { ($0.hour, $0.views) }, uniquingKeysWith: +)
            let hours = (0..<24).map { (label: hourLabel($0), views: views[$0] ?? 0) }
            if views.isEmpty {
                Text("No visits in this range yet.").font(.system(size: 12)).foregroundStyle(DS.textTertiary)
                    .frame(maxWidth: .infinity, minHeight: 140)
            } else {
                Chart(hours, id: \.label) { h in
                    BarMark(x: .value("Hour", h.label), y: .value("Views", h.views))
                        .foregroundStyle(DS.brand.opacity(0.85))
                        .cornerRadius(3)
                }
                .chartXAxis {
                    AxisMarks(values: ["12a", "3a", "6a", "9a", "12p", "3p", "6p", "9p"]) { _ in
                        AxisValueLabel()
                    }
                }
                .frame(height: 140)
            }
        }
        .cardStyle()
    }

    // MARK: Funnel

    private var funnel: some View {
        let t = stats.totals
        let steps: [(String, Int)] = [
            ("Visited the site", t.visitors),
            ("Clicked a sign-up button", t.ctaClicks + t.signupForms),
            ("Opened sign-up", t.signupViews),
            ("Created an account", t.signups),
            ("Went to checkout", t.checkouts),
            ("Started a trial", t.trialsStarted),
        ]
        let top = max(steps.first?.1 ?? 0, 1)
        return VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "Sign-up funnel")
            ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                HStack(spacing: 12) {
                    Text(step.0).font(.system(size: 12, weight: .medium)).foregroundStyle(DS.textPrimary)
                        .frame(width: 190, alignment: .leading)
                    GeometryReader { g in
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(DS.brand.opacity(1.0 - Double(i) * 0.12))
                            .frame(width: max(4, g.size.width * CGFloat(step.1) / CGFloat(top)))
                    }
                    .frame(height: 18)
                    Text("\(step.1)").font(.system(size: 12, weight: .bold, design: .default))
                        .frame(width: 54, alignment: .trailing)
                    Text(i == 0 ? "" : pct(100.0 * Double(step.1) / Double(top)))
                        .font(.system(size: 11)).foregroundStyle(DS.textTertiary)
                        .frame(width: 54, alignment: .trailing)
                }
            }
            Text("Button clicks count clicks, not people. New accounts from any source (web, iPhone app) in this range: \(t.newAccounts).")
                .font(.system(size: 11)).foregroundStyle(DS.textTertiary)
        }
        .cardStyle()
    }

    // MARK: Scroll depth

    private var scrollDepth: some View {
        let byPage = Dictionary(grouping: stats.scroll, by: \.path)
        let views = Dictionary(uniqueKeysWithValues: stats.pages.map { ($0.path, $0.visitors) })
        let paths = byPage.keys.sorted { (views[$0] ?? 0) > (views[$1] ?? 0) }.prefix(6)
        return VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "How far people scroll")
            if paths.isEmpty {
                emptyNote("No scroll data yet.")
            } else {
                ForEach(Array(paths), id: \.self) { path in
                    let total = max(views[path] ?? 0, 1)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(pageName(path)).font(.system(size: 12, weight: .medium))
                        HStack(spacing: 6) {
                            ForEach(["25", "50", "75", "100"], id: \.self) { d in
                                let n = byPage[path]?.first { $0.depth == d }?.visitors ?? 0
                                VStack(spacing: 2) {
                                    Text(pct(100.0 * Double(n) / Double(total))).font(.system(size: 11, weight: .semibold, design: .default))
                                    Text("\(d)%").font(.system(size: 9)).foregroundStyle(DS.textTertiary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(DS.brand.opacity(0.06 + 0.3 * Double(n) / Double(total)))
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    // MARK: Building blocks

    private func table(_ title: String, cols: [String], rows: [[String]], empty: String = "Nothing yet.") -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: title)
            if rows.isEmpty {
                emptyNote(empty)
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        ForEach(Array(cols.enumerated()), id: \.offset) { i, c in
                            Text(c).font(.system(size: 9, weight: .bold)).tracking(0.6).foregroundStyle(DS.textTertiary)
                                .frame(maxWidth: i == 0 ? .infinity : nil, alignment: i == 0 ? .leading : .trailing)
                                .frame(width: i == 0 ? nil : (c.count > 10 ? 120 : 70), alignment: .trailing)
                        }
                    }
                    .padding(.vertical, 6)
                    Divider()
                    ForEach(Array(rows.prefix(12).enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 8) {
                            ForEach(Array(row.enumerated()), id: \.offset) { i, cell in
                                Text(cell).font(.system(size: 12, weight: i == 0 ? .medium : .regular, design: i == 0 ? .default : .rounded))
                                    .foregroundStyle(i == 0 ? DS.textPrimary : DS.textSecondary)
                                    .lineLimit(1).truncationMode(.middle)
                                    .frame(maxWidth: i == 0 ? .infinity : nil, alignment: i == 0 ? .leading : .trailing)
                                    .frame(width: i == 0 ? nil : ((cols[safe: i]?.count ?? 0) > 10 ? 120 : 70), alignment: .trailing)
                            }
                        }
                        .padding(.vertical, 7)
                        Divider().opacity(0.5)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .cardStyle()
    }

    private func breakdown(_ title: String, _ items: [SiteStats.Named]) -> some View {
        let total = max(items.map(\.visitors).reduce(0, +), 1)
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: title)
            if items.isEmpty { emptyNote("Nothing yet.") }
            ForEach(items.prefix(8)) { item in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(item.name.isEmpty ? "Unknown" : item.name.capitalized(with: nil))
                            .font(.system(size: 12, weight: .medium)).lineLimit(1)
                        Spacer()
                        Text(pct(100.0 * Double(item.visitors) / Double(total)))
                            .font(.system(size: 11, design: .default)).foregroundStyle(DS.textSecondary)
                    }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(DS.cardBorder.opacity(0.5))
                            Capsule().fill(DS.brand).frame(width: g.size.width * CGFloat(item.visitors) / CGFloat(total))
                        }
                    }
                    .frame(height: 5)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .cardStyle()
    }

    private func emptyNote(_ s: String) -> some View {
        Text(s).font(.system(size: 12)).foregroundStyle(DS.textTertiary).padding(.vertical, 8)
    }

    private func legend(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).font(.system(size: 11)).foregroundStyle(DS.textSecondary)
        }
    }

    // MARK: Formatting

    private func trend(_ now: Int, _ before: Int) -> Double? {
        guard before > 0 else { return nil }
        return 100.0 * Double(now - before) / Double(before)
    }
    private func pct(_ v: Double) -> String { String(format: v >= 10 || v == 0 ? "%.0f%%" : "%.1f%%", v) }
    private func duration(_ s: Double) -> String {
        let n = Int(s.rounded())
        return n < 60 ? "\(n)s" : "\(n / 60)m \(n % 60)s"
    }
    private func hourLabel(_ h: Int) -> String { h == 0 ? "12a" : h < 12 ? "\(h)a" : h == 12 ? "12p" : "\(h - 12)p" }
    private func pageName(_ path: String) -> String { sitePageName(path) }
    private func countryName(_ code: String) -> String {
        Locale.current.localizedString(forRegionCode: code) ?? code
    }

    // MARK: Load

    private func load() async {
        isLoading = true
        let to = Date()
        let from = Calendar.current.date(byAdding: .day, value: -range.days, to: to) ?? to
        do {
            stats = try await SupabaseAdminService.shared.fetchSiteStats(from: from, to: to)
            promotions = (try? await SupabaseAdminService.shared.fetchSitePromotions(from: from, to: to)) ?? promotions
            error = nil
            lastUpdated = Date()
        } catch {
            self.error = "Couldn't load website analytics: \(error.localizedDescription)"
        }
        isLoading = false
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}


/// Friendly names for site paths (Website tables and Visitors right now).
func sitePageName(_ path: String) -> String {
    switch path {
    case "/", "/index.html": return "Homepage"
    case "/referral-program.html": return "Referral program"
    case "/community-growth-partners.html": return "Growth Partners page"
    case "/app/signup": return "Sign-up (web app)"
    case "/app/plan": return "Plan picker (web app)"
    case "/app/plan/trial", "/app/trial": return "Trial page (web app)"
    default: return path
    }
}

// MARK: - Visitors right now

/// Everyone on bakeriapp.com in the last 5 minutes (admin_site_live): the page
/// they're on, where they came from, device and country. Refreshes every 15 s.
struct LiveVisitorsCard: View {
    struct Visitor: Decodable, Identifiable {
        let path: String?
        let event: String?
        let device: String?
        let country: String?
        let last_seen: String
        let source: String?
        let campaign: String?
        let landing: String?
        let pages: Int
        var id: String { last_seen + (path ?? "") + (source ?? "") }
        var seen: Date? {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return f.date(from: last_seen) ?? ISO8601DateFormatter().date(from: last_seen)
        }
    }
    struct Live: Decodable { var count = 0; var visitors: [Visitor] = [] }

    @State private var live = Live()
    @State private var loaded = false
    @State private var error: String?
    private let tick = Timer.publish(every: 15, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                SectionLabel(text: "Visitors right now")
                LiveIndicator()
                Text("\(live.count) in the last 5 minutes")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(DS.textSecondary)
                Spacer()
                if !loaded { ProgressView().scaleEffect(0.6) }
            }
            if let error {
                Text(error).font(.system(size: 12)).foregroundStyle(DS.danger)
            } else if loaded && live.visitors.isEmpty {
                Text("Nobody on the site right now.").font(.system(size: 12)).foregroundStyle(DS.textTertiary)
            } else {
                VStack(spacing: 0) {
                    ForEach(live.visitors) { v in
                        HStack(spacing: 12) {
                            Image(systemName: v.device == "mobile" ? "iphone" : v.device == "tablet" ? "ipad" : "desktopcomputer")
                                .foregroundStyle(DS.textSecondary).frame(width: 18)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(sitePageName(v.path ?? "/")).font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.textPrimary)
                                Text(detail(v)).font(.system(size: 11)).foregroundStyle(DS.textTertiary)
                            }
                            Spacer()
                            Text(ago(v.seen)).font(.system(size: 11)).foregroundStyle(DS.textTertiary)
                        }
                        .padding(.vertical, 8)
                        if v.id != live.visitors.last?.id { Divider() }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
        .task { await load() }
        .onReceive(tick) { _ in Task { await load() } }
    }

    private func detail(_ v: Visitor) -> String {
        var parts: [String] = []
        let src = (v.source ?? "direct").capitalized
        parts.append(v.campaign.map { "\(src) · \($0)" } ?? src)
        if let c = v.country { parts.append(Locale.current.localizedString(forRegionCode: c) ?? c) }
        parts.append(v.pages == 1 ? "1 page" : "\(v.pages) pages")
        if let l = v.landing, l != v.path { parts.append("came in on \(sitePageName(l))") }
        return parts.joined(separator: " · ")
    }

    private func ago(_ d: Date?) -> String {
        guard let d else { return "" }
        let s = max(0, Int(Date().timeIntervalSince(d)))
        return s < 60 ? "just now" : "\(s / 60) min ago"
    }

    private func load() async {
        do { live = try await SupabaseAdminService.shared.fetchSiteLive(); error = nil }
        catch { self.error = "Couldn’t load live visitors: \(error.localizedDescription)" }
        loaded = true
    }
}
