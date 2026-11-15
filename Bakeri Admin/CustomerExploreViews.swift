//
//  CustomerExploreViews.swift
//  Bakeri Admin
//
//  Drill-down for Customer Picture. A cohort page shows any slice of vendors
//  (a customer type, plus filters stacked by clicking), how it compares with
//  the ICP, every breakdown (each value clickable to go deeper) and its
//  members. A vendor page shows one vendor in full, with every fact
//  clickable into the vendors who share it, and the vendors most like them.
//

import SwiftUI
import Charts

// MARK: - Breadcrumbs

struct CPBreadcrumbs: View {
    @Binding var path: [CPRoute]
    let profiles: [CustomerProfile]

    var body: some View {
        HStack(spacing: 6) {
            crumb("Customer Picture", index: 0, isLast: path.isEmpty)
            ForEach(Array(path.enumerated()), id: \.offset) { i, route in
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(DS.textTertiary)
                crumb(label(route), index: i + 1, isLast: i == path.count - 1)
            }
            Spacer()
        }
        .padding(.horizontal, 28).padding(.vertical, 10)
        .background(DS.cardBg)
        .overlay(alignment: .bottom) { Rectangle().fill(DS.cardBorder).frame(height: 1) }
    }

    private func label(_ r: CPRoute) -> String {
        if case .vendor(let id) = r { return profiles.first { $0.id == id }?.displayName ?? "Vendor" }
        return r.crumb
    }

    private func crumb(_ text: String, index: Int, isLast: Bool) -> some View {
        Button { path = Array(path.prefix(index)) } label: {
            Text(text).font(.system(size: 12, weight: isLast ? .semibold : .regular))
                .foregroundStyle(isLast ? DS.textPrimary : DS.brand).lineLimit(1)
        }
        .buttonStyle(.plain)
        .disabled(isLast)
    }
}

// MARK: - Vendor table (shared)

struct CPVendorTable: View {
    let rows: [CustomerProfile]
    let onOpen: (CustomerProfile) -> Void
    var onOpenSegment: ((CustomerSegment) -> Void)? = nil

    @State private var sort: Sort = .fit
    @State private var ascending = false

    enum Sort: String { case name, type, fit, value, checkout, avg, source, last }

    private var sorted: [CustomerProfile] {
        let r: [CustomerProfile]
        switch sort {
        case .name:     r = rows.sorted { $0.displayName.localizedCompare($1.displayName) == .orderedAscending }
        case .type:     r = rows.sorted { $0.segment.label < $1.segment.label }
        case .fit:      r = rows.sorted { $0.icpFit.score > $1.icpFit.score }
        case .value:    r = rows.sorted { $0.value_total > $1.value_total }
        case .checkout: r = rows.sorted { $0.checkoutShare > $1.checkoutShare }
        case .avg:      r = rows.sorted { $0.avgOrder > $1.avgOrder }
        case .source:   r = rows.sorted { $0.topSource < $1.topSource }
        case .last:     r = rows.sorted { ($0.lastOrder ?? .distantPast) > ($1.lastOrder ?? .distantPast) }
        }
        return ascending ? r.reversed() : r
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                head("Vendor", .name, 220); head("Type", .type, 160); head("ICP fit", .fit, 70)
                head("Order value", .value, 95); head("Checkout", .checkout, 75); head("Avg order", .avg, 80)
                head("Top source", .source, 85); head("Last order", .last, 90)
                Text("WHY THEY FIT").font(.system(size: 9, weight: .bold)).tracking(0.6).foregroundStyle(DS.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.bottom, 6)
            Divider()
            if rows.isEmpty {
                Text("No vendors here.").font(.system(size: 12)).foregroundStyle(DS.textTertiary).padding(.vertical, 12)
            }
            ForEach(sorted) { p in row(p); Rectangle().fill(DS.cardBorder.opacity(0.6)).frame(height: 0.5) }
        }
        .scrollsHorizontally(minWidth: 1180)
    }

    private func head(_ t: String, _ s: Sort, _ w: CGFloat) -> some View {
        Button {
            if sort == s { ascending.toggle() } else { sort = s; ascending = false }
        } label: {
            HStack(spacing: 3) {
                Text(t.uppercased()).font(.system(size: 9, weight: .bold)).tracking(0.6)
                if sort == s { Image(systemName: ascending ? "chevron.up" : "chevron.down").font(.system(size: 7, weight: .bold)) }
            }
            .foregroundStyle(sort == s ? DS.textPrimary : DS.textTertiary)
            .frame(width: w, alignment: .leading)
        }
        .buttonStyle(.plain)
    }

    private func row(_ p: CustomerProfile) -> some View {
        let fit = p.icpFit
        return HStack(spacing: 0) {
            Button { onOpen(p) } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.displayName).font(.system(size: 12, weight: .semibold)).foregroundStyle(DS.textPrimary).lineLimit(1)
                    Text(p.location ?? "—").font(.system(size: 10)).foregroundStyle(DS.textTertiary).lineLimit(1)
                }
                .frame(width: 220, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { onOpenSegment?(p.segment) } label: {
                HStack(spacing: 5) {
                    Circle().fill(p.segment.color).frame(width: 7, height: 7)
                    Text(p.segment.label).font(.system(size: 11)).foregroundStyle(onOpenSegment == nil ? DS.textSecondary : DS.brand).lineLimit(1)
                }
                .frame(width: 160, alignment: .leading)
            }
            .buttonStyle(.plain).disabled(onOpenSegment == nil)
            CPFitBadge(score: fit.score).frame(width: 70, alignment: .leading)
            Group {
                cell(Intel.money(p.value_total), 95)
                cell(p.value_total > 0 ? Intel.pct(p.checkoutShare) : "—", 75)
                cell(p.orders_total > 0 ? Intel.money(p.avgOrder) : "—", 80)
                cell(p.topSource, 85)
                cell(p.lastOrder.map { CRMDate.relative($0) } ?? "Never", 90)
            }
            Text(fit.reasons.prefix(3).joined(separator: " · "))
                .font(.system(size: 10.5)).foregroundStyle(DS.textSecondary).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture { onOpen(p) }
        .help(fit.reasons.joined(separator: "\n"))
    }

    private func cell(_ t: String, _ w: CGFloat) -> some View {
        Text(t).font(.system(size: 12)).monospacedDigit().foregroundStyle(DS.textPrimary).frame(width: w, alignment: .leading)
    }
}

struct CPFitBadge: View {
    let score: Int
    var body: some View {
        let color = score >= 60 ? DS.success : score >= 35 ? DS.gold : DS.textTertiary
        Text("\(score)").font(.system(size: 11, weight: .bold)).monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
    }
}

// MARK: - Cohort page

struct CPCohortView: View {
    let query: CPQuery
    let profiles: [CustomerProfile]
    @Binding var path: [CPRoute]

    private var members: [CustomerProfile] { profiles.filter(query.matches) }
    private var stats: SegmentStats { SegmentStats(segment: query.segment ?? .orderBook, members: members) }
    private var icp: SegmentStats { SegmentStats(segment: .creatorSeller, members: profiles.filter { $0.segment == .creatorSeller }) }
    private var everyone: SegmentStats { SegmentStats(segment: .orderBook, members: profiles) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                kpis
                HStack(alignment: .top, spacing: 16) {
                    compareCard.frame(maxWidth: .infinity)
                    valueChart.frame(maxWidth: .infinity)
                }
                breakdowns
                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel(text: "\(members.count) vendor\(members.count == 1 ? "" : "s")")
                    CPVendorTable(rows: members, onOpen: { path.append(.vendor($0.id)) },
                                  onOpenSegment: query.segment == nil ? { path.append(.cohort(CPQuery(segment: $0))) } : nil)
                }
                .cardStyle()
            }
            .padding(28)
        }
        .background(DS.pageBg)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            if let seg = query.segment {
                Image(systemName: seg.icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 44, height: 44).background(seg.color, in: Circle())
            } else {
                Image(systemName: "line.3.horizontal.decrease.circle.fill").font(.system(size: 30)).foregroundStyle(DS.ink)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(query.title).font(DS.display(26)).tracking(-0.5).foregroundStyle(DS.textPrimary)
                if let seg = query.segment {
                    HStack(spacing: 8) {
                        Text(seg.verdict.label).font(.system(size: 11, weight: .semibold)).foregroundStyle(seg.verdict.color)
                        Text(seg.summary).font(.system(size: 12)).foregroundStyle(DS.textSecondary)
                    }
                }
                if !query.facets.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(query.facets, id: \.self) { f in
                            Button {
                                var q = query; q.facets.removeAll { $0 == f }
                                path.append(.cohort(q))
                            } label: {
                                HStack(spacing: 4) {
                                    Text(f.label).font(.system(size: 11, weight: .medium))
                                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                                }
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(DS.chip, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .help("Remove this filter")
                        }
                    }
                }
            }
            Spacer()
        }
    }

    private var kpis: some View {
        let s = stats
        return HStack(spacing: 12) {
            tile("Vendors", "\(s.count)", "\(Intel.pct(Double(s.count) / Double(max(1, profiles.count)))) of all", s.drill("Vendors", group: "This group"))
            tile("Order value", Intel.money(s.value), "\(Intel.money(s.value90)) in 90 days", s.drill("Order value", group: "This group"))
            tile("Through checkout", Intel.pct(s.checkoutShare), Intel.money(s.checkout), s.drill("Paid through checkout", group: "This group"))
            tile("Average order", Intel.money(s.avgOrder), "\(s.orders) orders", s.drill("Average order", group: "This group"))
            tile("Visits from social", Intel.pct(s.socialShare), "\(s.visits) storefront visits", s.drill("Visits from social", group: "This group"))
            tile("Average ICP fit", String(format: "%.0f", s.avgFit), "\(s.members.filter { $0.icpFit.score >= 60 }.count) strong fits", s.drill("Average ICP fit", group: "This group"))
        }
    }

    private func tile(_ label: String, _ value: String, _ sub: String, _ drill: DrillTarget) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased()).font(.system(size: 9, weight: .bold)).tracking(0.8).foregroundStyle(DS.textTertiary)
            Text(value).font(DS.display(22)).monospacedDigit().foregroundStyle(DS.textPrimary).lineLimit(1).minimumScaleFactor(0.6)
            Text(sub).font(.system(size: 10)).foregroundStyle(DS.textSecondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle(padding: 14)
        .drill(drill)
    }

    /// This cohort against the ICP and everyone, trait by trait.
    private var compareCard: some View {
        let rows: [(String, KeyPath<SegmentStats, Double>, Bool)] = [
            ("Paid through checkout", \.checkoutShare, true),
            ("Visits from social", \.socialShare, true),
            ("Stripe connected", \.stripeShare, true),
            ("Sell digital", \.digitalShare, true),
            ("Do custom work", \.customShare, true),
            ("Average order", \.avgOrder, false),
            ("Months selling (avg)", \.avgActiveMonths, false),
        ]
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(text: "Compared with")
                Spacer()
                Button("ICP (creator sellers)") { path.append(.cohort(CPQuery(segment: .creatorSeller))) }
                    .buttonStyle(.link).font(.system(size: 10))
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 7) {
                GridRow {
                    Text("")
                    Text("THIS GROUP").font(.system(size: 9, weight: .bold)).foregroundStyle(DS.textTertiary)
                    Text("ICP").font(.system(size: 9, weight: .bold)).foregroundStyle(DS.berry)
                    Text("EVERYONE").font(.system(size: 9, weight: .bold)).foregroundStyle(DS.textTertiary)
                }
                ForEach(rows, id: \.0) { r in
                    GridRow {
                        Text(r.0).font(.system(size: 11.5)).foregroundStyle(DS.textSecondary)
                        Text(fmt(stats[keyPath: r.1], r.2, r.0)).font(.system(size: 12, weight: .bold)).monospacedDigit()
                            .drill(stats.drill(r.0, group: "This group"))
                        Text(fmt(icp[keyPath: r.1], r.2, r.0)).font(.system(size: 12)).monospacedDigit().foregroundStyle(DS.berry)
                            .drill(icp.drill(r.0, group: "ICP"))
                        Text(fmt(everyone[keyPath: r.1], r.2, r.0)).font(.system(size: 12)).monospacedDigit().foregroundStyle(DS.textSecondary)
                            .drill(everyone.drill(r.0, group: "Everyone"))
                    }
                }
            }
        }
        .cardStyle()
    }

    private func fmt(_ v: Double, _ pct: Bool, _ label: String) -> String {
        if pct { return Intel.pct(v) }
        return label.hasPrefix("Months") ? String(format: "%.1f", v) : Intel.money(v)
    }

    /// Order value by vendor, each bar opens that vendor.
    private var valueChart: some View {
        let top = members.filter { $0.value_total > 0 }.sorted { $0.value_total > $1.value_total }.prefix(12)
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Order value by vendor · click a bar")
            if top.isEmpty {
                Text("No sales in this group yet.").font(.system(size: 12)).foregroundStyle(DS.textTertiary).frame(maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    let maxV = top.first?.value_total ?? 1
                    ForEach(Array(top)) { p in
                        Button { path.append(.vendor(p.id)) } label: {
                            HStack(spacing: 8) {
                                Text(p.displayName).font(.system(size: 11)).foregroundStyle(DS.textPrimary).lineLimit(1)
                                    .frame(width: 150, alignment: .leading)
                                GeometryReader { g in
                                    HStack(spacing: 0) {
                                        Rectangle().fill(DS.berry).frame(width: g.size.width * CGFloat(p.value_checkout / maxV))
                                        Rectangle().fill(DS.tan.opacity(0.6)).frame(width: g.size.width * CGFloat((p.value_total - p.value_checkout) / maxV))
                                    }
                                    .clipShape(Capsule())
                                }
                                .frame(height: 9)
                                Text(Intel.money(p.value_total)).font(.system(size: 10)).monospacedDigit().frame(width: 60, alignment: .trailing)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack(spacing: 12) {
                    legend("Through checkout", DS.berry); legend("Paid outside Bakerï", DS.tan.opacity(0.6))
                }
            }
        }
        .cardStyle()
    }

    private func legend(_ t: String, _ c: Color) -> some View {
        HStack(spacing: 4) { Circle().fill(c).frame(width: 7, height: 7); Text(t).font(.system(size: 10)).foregroundStyle(DS.textSecondary) }
    }

    // MARK: Breakdowns

    private var breakdowns: some View {
        let dims = CPDimension.allCases.filter { d in
            if d == .segment { return query.segment == nil }
            return true
        }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(text: "Break it down")
                Text("Click any value to look only at those vendors").font(.system(size: 10)).foregroundStyle(DS.textTertiary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 14)], spacing: 14) {
                ForEach(dims) { d in breakdownCard(d) }
            }
        }
    }

    private func breakdownCard(_ dim: CPDimension) -> some View {
        var groups: [String: [CustomerProfile]] = [:]
        for p in members { for v in dim.values(p) { groups[v, default: []].append(p) } }
        let rows = groups.map { (key: $0.key, members: $0.value) }.sorted { $0.members.count > $1.members.count }
        let maxN = rows.first?.members.count ?? 1
        return VStack(alignment: .leading, spacing: 6) {
            Text(dim.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(DS.textPrimary)
            ForEach(rows.prefix(8), id: \.key) { r in
                let value = r.members.map(\.value_total).reduce(0, +)
                Button { open(dim, r.key) } label: {
                    HStack(spacing: 8) {
                        Text(r.key).font(.system(size: 11)).foregroundStyle(DS.brand).lineLimit(1)
                            .frame(width: 130, alignment: .leading)
                        GeometryReader { g in
                            Capsule().fill(DS.ink.opacity(0.75)).frame(width: max(4, g.size.width * CGFloat(r.members.count) / CGFloat(maxN)))
                        }
                        .frame(height: 7)
                        Text("\(r.members.count)").font(.system(size: 11, weight: .semibold)).monospacedDigit().frame(width: 24, alignment: .trailing)
                        Text(Intel.money(value)).font(.system(size: 10)).monospacedDigit().foregroundStyle(DS.textTertiary).frame(width: 52, alignment: .trailing)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if rows.count > 8 {
                Text("+ \(rows.count - 8) more").font(.system(size: 10)).foregroundStyle(DS.textTertiary)
            }
        }
        .cardStyle(padding: 14)
    }

    private func open(_ dim: CPDimension, _ value: String) {
        if dim == .segment, let seg = CustomerSegment.allCases.first(where: { $0.label == value }) {
            var q = query; q.segment = seg
            path.append(.cohort(q))
        } else if let f = dim.facet(value) {
            path.append(.cohort(query.adding(f)))
        }
    }
}

// MARK: - Vendor page

struct CPVendorView: View {
    let vendor: CustomerProfile
    let profiles: [CustomerProfile]
    @Binding var path: [CPRoute]
    var onOpenDossier: (UUID) -> Void

    private var similar: [CustomerProfile] {
        profiles.filter { $0.id != vendor.id }.sorted { vendor.distance(to: $0) < vendor.distance(to: $1) }.prefix(6).map { $0 }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 16) { salesCard; sellingCard }.frame(maxWidth: .infinity)
                    VStack(spacing: 16) { fitCard; factsCard }.frame(width: 380)
                }
                similarCard
            }
            .padding(28)
        }
        .background(DS.pageBg)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            InitialsAvatar(name: vendor.displayName, size: 52, cornerRadius: 26, color: vendor.segment.color)
            VStack(alignment: .leading, spacing: 4) {
                Text(vendor.displayName).font(DS.display(26)).tracking(-0.5)
                HStack(spacing: 8) {
                    Button { path.append(.cohort(CPQuery(segment: vendor.segment))) } label: {
                        HStack(spacing: 5) {
                            Circle().fill(vendor.segment.color).frame(width: 7, height: 7)
                            Text(vendor.segment.label).font(.system(size: 12, weight: .medium))
                        }
                    }
                    .buttonStyle(.link)
                    if let loc = vendor.location {
                        Text("·").foregroundStyle(DS.textTertiary)
                        facetLink(loc, .city(loc))
                    }
                    if let joined = vendor.joined {
                        Text("· joined \(joined.formatted(date: .abbreviated, time: .omitted))").font(.system(size: 12)).foregroundStyle(DS.textSecondary)
                    }
                }
            }
            Spacer()
            if let slug = vendor.slug, let url = URL(string: "https://bakeriapp.com/\(slug)") {
                Link(destination: url) { Label("Storefront", systemImage: "safari") }.buttonStyle(.outline)
            }
            Button { onOpenDossier(vendor.id) } label: { Label("Full account", systemImage: "person.text.rectangle") }
                .buttonStyle(.ink)
        }
    }

    private var salesCard: some View {
        let offline = vendor.value_total - vendor.value_checkout
        return VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "Sales")
            HStack(spacing: 18) {
                stat("Order value", Intel.money(vendor.value_total)).drill(orders("orders"))
                stat("Last 90 days", Intel.money(vendor.value_90))
                    .drill(orders("orders, last 90 days", from: Date().addingTimeInterval(-90 * 86_400)))
                stat("Orders", "\(vendor.orders_total)").drill(orders("orders"))
                stat("Average order", vendor.orders_total > 0 ? Intel.money(vendor.avgOrder) : "—")
                    .drill(orders("orders", note: "Average order = their total ÷ \(vendor.orders_total) orders."))
                stat("Months selling", "\(vendor.active_months)")
                    .drill(orders("orders", note: "Months selling = the number of different months these orders fall in."))
            }
            if vendor.value_total > 0 {
                GeometryReader { g in
                    HStack(spacing: 0) {
                        Rectangle().fill(DS.berry).frame(width: g.size.width * CGFloat(vendor.checkoutShare))
                        Rectangle().fill(DS.tan.opacity(0.6))
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 12)
                HStack {
                    facetLink("\(Intel.money(vendor.value_checkout)) through checkout", .checkout(CPDimension.checkout.values(vendor)[0]))
                    Spacer()
                    Text("\(Intel.money(offline)) paid outside Bakerï").font(.system(size: 11)).foregroundStyle(DS.textSecondary)
                        .drill(orders("orders paid outside Bakerï", flag: "offline"))
                }
            }
            HStack(spacing: 18) {
                stat("Buyers", "\(vendor.buyers)")
                    .drill(.query("\(vendor.displayName): buyers", "vendor_buyers", key: vendor.id.uuidString,
                                  note: "Value = orders from each buyer.", unit: .count, noun: ("buyer", "buyers")))
                stat("Repeat buyers", "\(vendor.repeat_buyers)")
                    .drill(.query("\(vendor.displayName): repeat buyers", "vendor_buyers", key: vendor.id.uuidString + ":repeat",
                                  note: "Buyers with more than one order.", unit: .count, noun: ("buyer", "buyers")))
                stat("Quotes", "\(vendor.quotes)").drill(orders("quotes", flag: "quotes"))
                stat("Deposits", "\(vendor.deposits)").drill(orders("deposit orders", flag: "deposits"))
                stat("Form orders", "\(vendor.form_orders)").drill(orders("form orders", flag: "forms"))
            }
            HStack(spacing: 6) {
                Text("Activity:").font(.system(size: 11)).foregroundStyle(DS.textSecondary)
                facetLink(CPDimension.activity.values(vendor)[0], .activity(CPDimension.activity.values(vendor)[0]))
            }
        }
        .cardStyle()
    }

    private var sellingCard: some View {
        let kinds: [(String, Int)] = [("digital", vendor.l_digital), ("custom", vendor.l_custom), ("ready_now", vendor.l_ready_now),
                                      ("preorder", vendor.l_preorder), ("physical", vendor.l_physical)]
        let sources: [(String, Int)] = [("Instagram", vendor.v_instagram), ("TikTok", vendor.v_tiktok),
                                        ("Facebook", vendor.v_facebook), ("Direct", vendor.v_direct)]
        let maxV = max(1, sources.map(\.1).max() ?? 1)
        return VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "What they sell · click to find others")
            HStack(spacing: 8) {
                ForEach(kinds.filter { $0.1 > 0 }, id: \.0) { k in
                    HStack(spacing: 4) {
                        Button { path.append(.cohort(CPQuery(facets: [.listing(k.0)]))) } label: {
                            Text(CPFacet.listingLabel(k.0)).font(.system(size: 11, weight: .medium))
                        }
                        .buttonStyle(.plain)
                        Text("· \(k.1)").font(.system(size: 11, weight: .medium))
                            .drill(.query("\(vendor.displayName): \(CPFacet.listingLabel(k.0).lowercased()) listings", "listings",
                                          key: "\(vendor.id.uuidString):\(k.0)", unit: .money, noun: ("listing", "listings")))
                    }
                    .padding(.horizontal, 9).padding(.vertical, 4).background(DS.chip, in: Capsule())
                }
                if kinds.allSatisfy({ $0.1 == 0 }) { Text("No listings").font(.system(size: 11)).foregroundStyle(DS.textTertiary) }
            }
            HStack(spacing: 4) {
                SectionLabel(text: "Where their storefront visits come from ·")
                Text("\(vendor.visits_total) total").font(.system(size: 11, weight: .semibold)).foregroundStyle(DS.textSecondary)
                    .drill(visitors("storefront visitors", nil))
            }
            ForEach(sources, id: \.0) { s in
                HStack(spacing: 8) {
                    Button { path.append(.cohort(CPQuery(facets: [.source(s.0)]))) } label: {
                        HStack(spacing: 8) {
                            Text(s.0).font(.system(size: 11)).foregroundStyle(DS.brand).frame(width: 80, alignment: .leading)
                            GeometryReader { g in
                                Capsule().fill(DS.ink.opacity(0.75)).frame(width: s.1 > 0 ? max(4, g.size.width * CGFloat(s.1) / CGFloat(maxV)) : 0)
                            }
                            .frame(height: 7)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Text("\(s.1)").font(.system(size: 11)).monospacedDigit().frame(width: 36, alignment: .trailing)
                        .drill(visitors("visitors from \(s.0)", ["Instagram": "instagram,ig", "TikTok": "tiktok",
                                                                 "Facebook": "facebook", "Direct": "direct"][s.0]))
                }
            }
        }
        .cardStyle()
    }

    private var fitCard: some View {
        let fit = vendor.icpFit
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionLabel(text: "ICP fit")
                Spacer()
                Button { path.append(.cohort(CPQuery(facets: [.fit(CPDimension.fit.values(vendor)[0])]))) } label: {
                    CPFitBadge(score: fit.score)
                }
                .buttonStyle(.plain).help("Vendors with a similar fit")
            }
            if fit.reasons.isEmpty {
                Text("Nothing in common with the ICP yet.").font(.system(size: 11)).foregroundStyle(DS.textTertiary)
            }
            ForEach(fit.reasons, id: \.self) { r in
                Label(r, systemImage: "checkmark").font(.system(size: 11)).foregroundStyle(DS.textSecondary)
            }
        }
        .cardStyle()
    }

    private var factsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Account")
            factRow("Stripe", vendor.stripe_ready ? "Connected" : "Not connected", .stripe(vendor.stripe_ready))
            factRow("Plan", CPDimension.plan.values(vendor)[0], .plan(CPDimension.plan.values(vendor)[0]))
            factRow("Joined via", vendor.referrer.map { "Referral from \($0)" } ?? "Not referred", .referred(vendor.referrer != nil))
            if let r = vendor.referrer, let ref = profiles.first(where: { $0.displayName == r || ($0.name ?? "").localizedCaseInsensitiveContains(r) }) {
                Button { path.append(.vendor(ref.id)) } label: { Label("Open \(ref.displayName)", systemImage: "arrow.right.circle") }
                    .buttonStyle(.link).font(.system(size: 11))
            }
            HStack {
                Text("Last seen").font(.system(size: 11)).foregroundStyle(DS.textSecondary)
                Spacer()
                Text(CRMDate.relative(vendor.lastSeen)).font(.system(size: 11, weight: .medium))
            }
            HStack {
                Text("Email").font(.system(size: 11)).foregroundStyle(DS.textSecondary)
                Spacer()
                Text(vendor.email ?? "—").font(.system(size: 11)).textSelection(.enabled)
            }
        }
        .cardStyle()
    }

    private func factRow(_ label: String, _ value: String, _ facet: CPFacet) -> some View {
        HStack {
            Text(label).font(.system(size: 11)).foregroundStyle(DS.textSecondary)
            Spacer()
            facetLink(value, facet)
        }
    }

    private var similarCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Vendors most like \(vendor.displayName)")
            Text("Closest on how they sell: checkout use, social traffic, order size, months selling, what they list.")
                .font(.system(size: 10)).foregroundStyle(DS.textTertiary)
            CPVendorTable(rows: similar, onOpen: { path.append(.vendor($0.id)) },
                          onOpenSegment: { path.append(.cohort(CPQuery(segment: $0))) })
        }
        .cardStyle()
    }

    /// This vendor's storefront visitors (optionally from some sources only).
    private func visitors(_ what: String, _ sources: String?) -> DrillTarget {
        .query("\(vendor.displayName): \(what)", "shop_visitors",
               key: [vendor.id.uuidString, sources].compactMap { $0 }.joined(separator: ":"),
               note: "Value = page views; together they make the visits number.", unit: .count, noun: ("visitor", "visitors"))
    }

    /// This vendor's orders (optionally one kind), for drill-downs.
    private func orders(_ what: String, flag: String? = nil, from: Date? = nil, note: String? = nil) -> DrillTarget {
        .query("\(vendor.displayName): \(what)", "orders", from: from, to: from == nil ? nil : Date(),
               key: [vendor.id.uuidString, flag].compactMap { $0 }.joined(separator: ":"), note: note, unit: .money)
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.system(size: 15, weight: .bold)).monospacedDigit().foregroundStyle(DS.textPrimary)
            Text(label).font(.system(size: 9)).foregroundStyle(DS.textTertiary)
        }
    }

    private func facetLink(_ text: String, _ facet: CPFacet) -> some View {
        Button { path.append(.cohort(CPQuery(facets: [facet]))) } label: {
            Text(text).font(.system(size: 11, weight: .medium)).foregroundStyle(DS.brand)
        }
        .buttonStyle(.plain)
        .help("See every vendor with this")
    }
}
