//
//  UsageView.swift
//  Bakeri Admin
//
//  Who uses what: feature adoption across vendors, who uses a chosen feature,
//  a vendor × feature map, and screen opens from the iPhone and web apps.
//

import SwiftUI
import Charts

struct UsageView: View {
    var onNavigateToUser: (UUID) -> Void = { _ in }

    @State private var snapshot: UsageSnapshot?
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var period: UsagePeriod = .last30
    @State private var selectedFeature: String?
    @State private var showInactive = false

    private var vendors: [UsageVendor] { snapshot?.vendors ?? [] }
    private var adoption: [Usage.Adoption] { Usage.adoption(vendors, period) }
    private var activeVendors: [UsageVendor] { vendors.filter { $0.breadth(period) > 0 } }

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
                            adoptionCard.frame(maxWidth: .infinity)
                            whoCard.frame(width: 380)
                        }
                        matrixCard
                        screensCard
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
                Text("Usage").font(DS.display(30)).tracking(-0.7).foregroundStyle(DS.textPrimary)
                Text("Which parts of Bakerï each vendor actually uses. Updated \(CRMDate.relative(CRMDate.parse(snapshot?.generated_at))).")
                    .font(.system(size: 12)).foregroundStyle(DS.textSecondary)
            }
            Spacer()
            Picker("", selection: $period) {
                ForEach(UsagePeriod.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 220)
            Button { Task { await load() } } label: {
                if isLoading { ProgressView().scaleEffect(0.5).frame(width: 14, height: 14) }
                else { Label("Refresh", systemImage: "arrow.clockwise") }
            }
        }
    }

    private var kpis: some View {
        let days = period == .last30 ? 30 : 36_500
        let onApp = vendors.filter { $0.seenOnApp(within: days) }.count
        let onWeb = vendors.filter { $0.seenOnWeb(within: days) }.count
        let both = vendors.filter { $0.seenOnApp(within: days) && $0.seenOnWeb(within: days) }.count
        let broad = vendors.filter { $0.breadth(period) >= 3 }.count
        let top = adoption.max { $0.vendors < $1.vendors }
        let avg = activeVendors.isEmpty ? 0 : Double(activeVendors.map { $0.breadth(period) }.reduce(0, +)) / Double(activeVendors.count)
        let phrase = period.rawValue.lowercased()
        return HStack(spacing: 14) {
            kpi("Using the iPhone app", "\(onApp)", sub: "\(both) also use the web app", accent: DS.ink,
                drill: .rows("Using the iPhone app — \(phrase)", rows(vendors.filter { $0.seenOnApp(within: days) }, at: \.lastApp)))
            kpi("Using the web app", "\(onWeb)", sub: "of \(vendors.count) vendors", accent: DS.brand,
                drill: .rows("Using the web app — \(phrase)", rows(vendors.filter { $0.seenOnWeb(within: days) }, at: \.lastWeb)))
            kpi("Using 3+ features", "\(broad)", sub: String(format: "Active vendors use %.1f features on average", avg), accent: DS.success,
                drill: .rows("Using 3+ features — \(phrase)", rows(vendors.filter { $0.breadth(period) >= 3 }, value: { Double($0.breadth(period)) }),
                             note: "Value = how many features each uses.", unit: .count))
            kpi("Most used feature", top?.feature.label ?? "—",
                sub: top.map { "\($0.vendors) vendors · \($0.uses) uses" } ?? "", accent: top?.feature.area.color ?? DS.tan,
                drill: top.map { featureDrill($0.feature.key) })
        }
    }

    // MARK: - Drill-downs (Drill.swift)

    private func rows(_ list: [UsageVendor], at: KeyPath<UsageVendor, Date?> = \.lastActive,
                      value: (UsageVendor) -> Double? = { _ in nil }) -> [DrillRow] {
        list.map { v in
            let used = v.features.filter { $0.count(period) > 0 }.map { UsageFeature.lookup($0.key).label }
            return DrillRow(id: v.id.uuidString, userId: v.id, title: v.displayName,
                            subtitle: used.isEmpty ? "No feature use \(period.rawValue.lowercased())" : used.joined(separator: ", "),
                            value: value(v), at: v[keyPath: at])
        }
    }
    /// Vendors who used a feature (value = uses).
    private func featureDrill(_ key: String) -> DrillTarget {
        let f = UsageFeature.lookup(key)
        let users = vendors.filter { $0.uses(key, period) > 0 }
        return .rows("\(f.label) — \(period.rawValue.lowercased())", users.map { v in
            DrillRow(id: v.id.uuidString, userId: v.id, title: v.displayName, subtitle: "last used \(CRMDate.relative(v.lastUsed(key)))",
                     value: Double(v.uses(key, period)), at: v.lastUsed(key))
        }, note: "Value = times used. Together they make the uses number.", unit: .count, noun: ("vendor", "vendors"))
    }
    /// Vendors who opened a screen (value = opens).
    private func screenDrill(_ key: String) -> DrillTarget {
        let users = vendors.compactMap { v -> DrillRow? in
            let hits = v.screens.filter { $0.key == key }
            let n = hits.map { $0.count(period) }.reduce(0, +)
            guard n > 0 else { return nil }
            return DrillRow(id: v.id.uuidString, userId: v.id, title: v.displayName,
                            subtitle: hits.filter { $0.count(period) > 0 }.map { $0.platform == "web" ? "Web" : "iPhone" }.joined(separator: " + "),
                            value: Double(n), at: hits.compactMap(\.lastDate).max())
        }
        return .rows("\(Usage.prettify(key)) — \(period.rawValue.lowercased())", users,
                     note: "Value = times opened.", unit: .count, noun: ("person", "people"))
    }

    private func kpi(_ label: String, _ value: String, sub: String, accent: Color, drill: DrillTarget?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label.uppercased()).font(.system(size: 9, weight: .bold)).tracking(0.8).foregroundStyle(DS.textTertiary)
            Text(value).font(DS.display(24)).tracking(-0.4).foregroundStyle(DS.textPrimary).lineLimit(1).minimumScaleFactor(0.6)
            Text(sub).font(.system(size: 11)).foregroundStyle(DS.textSecondary).lineLimit(2)
            Rectangle().fill(accent).frame(height: 3).clipShape(Capsule())
        }
        .cardStyle()
        .frame(maxWidth: .infinity)
        .drill(drill)
    }

    // MARK: - Feature adoption

    private var adoptionCard: some View {
        let total = max(vendors.count, 1)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                SectionLabel(text: "Feature adoption")
                Spacer()
                Text("Vendors who used each feature · click one to see who")
                    .font(.system(size: 10)).foregroundStyle(DS.textTertiary)
            }
            ForEach(UsageArea.allCases) { area in
                let rows = adoption.filter { $0.feature.area == area }
                if !rows.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Circle().fill(area.color).frame(width: 7, height: 7)
                            Text(area.rawValue).font(.system(size: 11, weight: .semibold)).foregroundStyle(DS.textPrimary)
                        }
                        .padding(.top, 4)
                        ForEach(rows.sorted { $0.vendors > $1.vendors }) { row in
                            adoptionRow(row, total: total)
                        }
                    }
                }
            }
        }
        .cardStyle()
    }

    private func adoptionRow(_ row: Usage.Adoption, total: Int) -> some View {
        let selected = (selectedFeature ?? topFeatureKey) == row.feature.key
        let share = Double(row.vendors) / Double(total)
        return Button { selectedFeature = row.feature.key } label: {
            HStack(spacing: 10) {
                Image(systemName: row.feature.icon)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(selected ? .white : row.feature.area.color)
                    .frame(width: 22, height: 22)
                    .background(selected ? DS.ink : row.feature.area.color.opacity(0.12), in: Circle())
                Text(row.feature.label)
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .foregroundStyle(row.vendors == 0 ? DS.textTertiary : DS.textPrimary)
                    .frame(width: 150, alignment: .leading)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(DS.chip)
                        Capsule().fill(row.feature.area.color.opacity(0.85))
                            .frame(width: max(row.vendors > 0 ? 6 : 0, g.size.width * share))
                    }
                }
                .frame(height: 8)
                Text("\(row.vendors)")
                    .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(DS.textPrimary).frame(width: 26, alignment: .trailing)
                Text(row.uses == 1 ? "1 use" : "\(row.uses) uses")
                    .font(.system(size: 10)).monospacedDigit()
                    .foregroundStyle(DS.textTertiary).frame(width: 58, alignment: .trailing)
            }
            .padding(.vertical, 4).padding(.horizontal, 6)
            .background(selected ? DS.chip : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(row.vendors) of \(vendors.count) vendors (\(Intel.pct(share)))")
    }

    private var topFeatureKey: String? { adoption.max { $0.vendors < $1.vendors }?.feature.key }

    // MARK: - Who uses it

    private var whoCard: some View {
        let key = selectedFeature ?? topFeatureKey ?? ""
        let feature = UsageFeature.lookup(key)
        let users = vendors.filter { $0.uses(key, period) > 0 }.sorted { $0.uses(key, period) > $1.uses(key, period) }
        let lapsed = period == .last30
            ? vendors.filter { $0.uses(key, .allTime) > 0 && $0.uses(key, .last30) == 0 }
                .sorted { ($0.lastUsed(key) ?? .distantPast) > ($1.lastUsed(key) ?? .distantPast) }
            : []
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: feature.icon).foregroundStyle(.white)
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 28, height: 28).background(feature.area.color, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(feature.label).font(.system(size: 15, weight: .bold)).foregroundStyle(DS.textPrimary)
                    Text("\(users.count) using it · \(period.rawValue.lowercased())")
                        .font(.system(size: 11)).foregroundStyle(DS.textSecondary)
                        .drill(featureDrill(key))
                }
            }
            if users.isEmpty {
                Text("Nobody used this \(period == .last30 ? "in the last 30 days" : "yet").")
                    .font(.system(size: 12)).foregroundStyle(DS.textTertiary).padding(.vertical, 8)
            }
            ForEach(users.prefix(14)) { v in
                vendorLine(v, detail: "\(v.uses(key, period)) · \(CRMDate.relative(v.lastUsed(key)))")
            }
            if users.count > 14 {
                Text("+ \(users.count - 14) more").font(.system(size: 11)).foregroundStyle(DS.textTertiary)
                    .drill(featureDrill(key))
            }
            if !lapsed.isEmpty {
                Divider().padding(.vertical, 2)
                SectionLabel(text: "Used it before, not this month")
                ForEach(lapsed.prefix(8)) { v in
                    vendorLine(v, detail: "last \(CRMDate.relative(v.lastUsed(key)))", muted: true)
                }
            }
        }
        .cardStyle()
    }

    private func vendorLine(_ v: UsageVendor, detail: String, muted: Bool = false) -> some View {
        Button { onNavigateToUser(v.id) } label: {
            HStack(spacing: 8) {
                InitialsAvatar(name: v.displayName, size: 24, cornerRadius: 12, color: muted ? DS.tan : DS.ink)
                Text(v.displayName).font(.system(size: 12, weight: .medium))
                    .foregroundStyle(muted ? DS.textSecondary : DS.textPrimary).lineLimit(1)
                Spacer(minLength: 6)
                platformDots(v)
                Text(detail).font(.system(size: 10)).monospacedDigit().foregroundStyle(DS.textTertiary).lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func platformDots(_ v: UsageVendor) -> some View {
        HStack(spacing: 3) {
            if v.seenOnApp(within: 30) {
                Image(systemName: "iphone").font(.system(size: 9)).foregroundStyle(DS.textSecondary).help("iPhone app in the last 30 days")
            }
            if v.seenOnWeb(within: 30) {
                Image(systemName: "laptopcomputer").font(.system(size: 9)).foregroundStyle(DS.textSecondary).help("Web app in the last 30 days")
            }
        }
    }

    // MARK: - Vendor × feature map

    private var matrixCard: some View {
        let columns = adoption.filter { $0.vendors > 0 }.sorted {
            ($0.feature.area.rawValue, -$0.vendors) < ($1.feature.area.rawValue, -$1.vendors)
        }.map(\.feature)
        let rows = (showInactive ? vendors : activeVendors).sorted {
            ($0.breadth(period), $0.totalUses(period)) > ($1.breadth(period), $1.totalUses(period))
        }
        let maxUses = max(1, rows.flatMap { v in columns.map { v.uses($0.key, period) } }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel(text: "Who uses what")
                Text("\(rows.count) vendors × \(columns.count) features").font(.system(size: 10)).foregroundStyle(DS.textTertiary)
                Spacer()
                Toggle("Show vendors with no activity", isOn: $showInactive)
                    .toggleStyle(.checkbox).font(.system(size: 11))
            }
            ScrollView(.horizontal, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        Color.clear.frame(width: 200, height: 1)
                        ForEach(columns) { f in
                            Image(systemName: f.icon)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(f.area.color)
                                .frame(width: 30, height: 26)
                                .help(f.label)
                                .onTapGesture { selectedFeature = f.key }
                        }
                        Text("Features").font(.system(size: 9, weight: .bold)).tracking(0.6)
                            .foregroundStyle(DS.textTertiary).frame(width: 64)
                    }
                    Rectangle().fill(DS.cardBorder).frame(height: 1)
                    ForEach(rows) { v in
                        HStack(spacing: 0) {
                            Button { onNavigateToUser(v.id) } label: {
                                HStack(spacing: 6) {
                                    Text(v.displayName).font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(DS.textPrimary).lineLimit(1)
                                    Spacer(minLength: 4)
                                    platformDots(v)
                                }
                                .frame(width: 188, alignment: .leading)
                                .padding(.trailing, 12)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            ForEach(columns) { f in
                                let n = v.uses(f.key, period)
                                cell(n: n, max: maxUses, color: f.area.color)
                                    .frame(width: 30, height: 24)
                                    .help(n > 0 ? "\(v.displayName) · \(f.label): \(n) (last \(CRMDate.relative(v.lastUsed(f.key))))" : "\(v.displayName) · \(f.label): not used")
                            }
                            Text("\(v.breadth(period))").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(DS.textSecondary).frame(width: 64)
                                .drill(.rows("\(v.displayName): features used — \(period.rawValue.lowercased())",
                                             v.features.filter { $0.count(period) > 0 }.map {
                                                 DrillRow(id: $0.key, userId: v.id, title: UsageFeature.lookup($0.key).label,
                                                          value: Double($0.count(period)), at: $0.lastDate) },
                                             note: "Value = times used.", unit: .count, noun: ("feature", "features")))
                        }
                        Rectangle().fill(DS.cardBorder.opacity(0.6)).frame(height: 0.5)
                    }
                }
            }
            HStack(spacing: 14) {
                ForEach(UsageArea.allCases.filter { a in columns.contains { $0.area == a } }) { a in
                    HStack(spacing: 5) {
                        Circle().fill(a.color).frame(width: 7, height: 7)
                        Text(a.rawValue).font(.system(size: 10)).foregroundStyle(DS.textSecondary)
                    }
                }
                Spacer()
                Text("Bigger dot = more use. Hover for counts.").font(.system(size: 10)).foregroundStyle(DS.textTertiary)
            }
        }
        .cardStyle()
    }

    @ViewBuilder
    private func cell(n: Int, max: Int, color: Color) -> some View {
        if n == 0 {
            Circle().fill(DS.chip).frame(width: 5, height: 5)
        } else {
            // Square-root scale so one heavy user doesn't flatten everyone else.
            let t = (Double(n) / Double(max)).squareRoot()
            Circle().fill(color.opacity(0.35 + 0.65 * t)).frame(width: 8 + 10 * t, height: 8 + 10 * t)
        }
    }

    // MARK: - Screens (app_events)

    private var screensCard: some View {
        let screens = Usage.screens(vendors, period)
        let daily = snapshot?.daily_screens ?? []
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel(text: "Screens opened in the apps")
                Spacer()
                HStack(spacing: 12) {
                    legend("iPhone", DS.ink)
                    legend("Web", DS.brand)
                }
            }
            if screens.isEmpty {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 18)).foregroundStyle(DS.tan)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Screen tracking has just been switched on.")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.textPrimary)
                        Text("Every time a vendor opens a screen in the web app or the next iPhone build, it's logged here: which screens, how often and by whom. The feature counts above already cover history, because they come from what vendors have created.")
                            .font(.system(size: 12)).foregroundStyle(DS.textSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 6)
            } else {
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) {
                        let top = screens.first?.total ?? 1
                        ForEach(screens.prefix(14)) { s in
                            HStack(spacing: 10) {
                                Text(Usage.prettify(s.key)).font(.system(size: 12)).foregroundStyle(DS.textPrimary)
                                    .frame(width: 140, alignment: .leading).lineLimit(1)
                                GeometryReader { g in
                                    HStack(spacing: 0) {
                                        Rectangle().fill(DS.ink).frame(width: g.size.width * CGFloat(s.ios) / CGFloat(top))
                                        Rectangle().fill(DS.brand).frame(width: g.size.width * CGFloat(s.web) / CGFloat(top))
                                    }
                                    .clipShape(Capsule())
                                }
                                .frame(height: 8)
                                Text("\(s.total)").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                                    .frame(width: 40, alignment: .trailing)
                                    .drill(screenDrill(s.key))
                                Text("\(s.people) ppl").font(.system(size: 10)).foregroundStyle(DS.textTertiary)
                                    .frame(width: 44, alignment: .trailing)
                                    .drill(screenDrill(s.key))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    Chart(daily, id: \.self) { d in
                        if let date = d.date {
                            BarMark(x: .value("Day", date, unit: .day), y: .value("People", d.people))
                                .foregroundStyle(by: .value("Platform", d.platform == "web" ? "Web" : "iPhone"))
                        }
                    }
                    .chartForegroundStyleScale(["iPhone": DS.ink, "Web": DS.brand])
                    .chartLegend(.hidden)
                    .chartYAxisLabel("People per day")
                    .frame(width: 360, height: 220)
                    .chartDrill(Date.self) { d in
                        // Days are UTC, as the server groups them.
                        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
                        let comps = Calendar.current.dateComponents([.year, .month, .day], from: d)
                        guard let start = utc.date(from: comps) else { return nil }
                        return .query("In the apps, \(drillDayTitle(d))", "app_people", from: start,
                                      to: start.addingTimeInterval(86_400), note: "Value = screens opened.", unit: .count)
                    }
                }
            }
        }
        .cardStyle()
    }

    private func legend(_ label: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).font(.system(size: 10)).foregroundStyle(DS.textSecondary)
        }
    }

    // MARK: - Load

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            snapshot = try await SupabaseAdminService.shared.fetchFeatureUsage()
            errorText = nil
        } catch {
            errorText = "Couldn't load usage: \(error.localizedDescription)"
        }
    }
}
