//
//  AcquisitionModels.swift
//  Bakeri Admin
//
//  Customer Picture + Acquisition. Every vendor's behaviour from
//  admin_customer_profiles() is sorted into a customer type and scored
//  against the ICP (makers like Cookies by Steph: they sell through their
//  Bakerï link and get paid through checkout). Plus the shared roadmap,
//  experiment log, interviews and written ICP, and the weekly funnel.
//

import SwiftUI

// MARK: - Customer profile

struct CustomerProfile: Decodable, Identifiable, Hashable {
    let id: UUID
    let name: String?
    let slug: String?
    let email: String?
    let joined_at: String?
    let city: String?
    let region: String?
    let country: String?
    let setup_done: Bool
    let stripe_ready: Bool
    let plan_tier: String?
    let plan_status: String?
    let grandfathered: Bool
    let orders_total: Int
    let orders_90: Int
    let value_total: Double
    let value_checkout: Double
    let value_90: Double
    let quotes: Int
    let deposits: Int
    let form_orders: Int
    let active_months: Int
    let first_order_at: String?
    let last_order_at: String?
    let buyers: Int
    let repeat_buyers: Int
    let l_digital: Int
    let l_custom: Int
    let l_ready_now: Int
    let l_preorder: Int
    let l_physical: Int
    let visits_total: Int
    let visits_90: Int
    let v_instagram: Int
    let v_tiktok: Int
    let v_facebook: Int
    let v_direct: Int
    let last_app_at: String?
    let last_web_at: String?
    let referred_by: String?
    let crm_referred_by: String?

    var displayName: String { name?.isEmpty == false ? name! : (email ?? "Unknown") }
    var joined: Date? { CRMDate.parse(joined_at) }
    var lastOrder: Date? { CRMDate.parse(last_order_at) }
    var lastSeen: Date? { [CRMDate.parse(last_app_at), CRMDate.parse(last_web_at)].compactMap { $0 }.max() }
    var location: String? {
        let parts = [city, region].compactMap { $0?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
    var referrer: String? { referred_by ?? crm_referred_by }

    /// Share of order value paid through Bakerï checkout (0–1).
    var checkoutShare: Double { value_total > 0 ? value_checkout / value_total : 0 }
    var avgOrder: Double { orders_total > 0 ? value_total / Double(orders_total) : 0 }
    var listings: Int { l_digital + l_custom + l_ready_now + l_preorder + l_physical }
    var socialVisits: Int { v_instagram + v_tiktok + v_facebook }
    /// Share of storefront visits from social apps (0–1).
    var socialShare: Double { visits_total > 0 ? Double(socialVisits) / Double(visits_total) : 0 }
    var repeatShare: Double { buyers > 0 ? Double(repeat_buyers) / Double(buyers) : 0 }
    var ordersPerActiveMonth: Double { active_months > 0 ? Double(orders_total) / Double(active_months) : 0 }
    var daysSinceOrder: Int? { lastOrder.map { Intel.days(since: $0) } }

    var topSource: String {
        let s = [("Instagram", v_instagram), ("TikTok", v_tiktok), ("Facebook", v_facebook), ("Direct", v_direct)]
        guard let top = s.max(by: { $0.1 < $1.1 }), top.1 > 0 else { return "—" }
        return top.0
    }

    var segment: CustomerSegment { CustomerSegment.classify(self) }

    /// 0–100: how closely this vendor matches the ICP, with reasons.
    var icpFit: (score: Int, reasons: [String]) {
        var s = 0.0
        var why: [String] = []
        if value_checkout > 0 {
            s += 30 * min(1, checkoutShare / 0.6)
            why.append("\(Intel.pct(checkoutShare)) of sales through checkout")
        }
        if visits_total > 0 {
            s += 20 * min(1, socialShare / 0.5)
            if socialShare >= 0.3 { why.append("\(Intel.pct(socialShare)) of visits from social") }
        }
        if active_months >= 2 || repeat_buyers > 0 {
            s += 15 * min(1, Double(active_months) / 4)
            if repeat_buyers > 0 { why.append("\(repeat_buyers) repeat buyers") }
        }
        if l_digital + l_preorder + l_ready_now + l_physical > 0 {
            s += 10
            why.append("sells from listings (\(listings))")
        }
        if stripe_ready { s += 10; why.append("Stripe connected") }
        if let d = daysSinceOrder, d <= 30 { s += 10; why.append("sold in the last 30 days") }
        else if let seen = lastSeen, Intel.days(since: seen) <= 30 { s += 5 }
        if referrer != nil { s += 5; why.append("referred by \(referrer!)") }
        return (Int(min(100, s.rounded())), why)
    }
}

// MARK: - Customer types

enum CustomerSegment: String, CaseIterable, Identifiable {
    case creatorSeller, customStudio, orderBook, occasional, setUpNotSelling, signedUpOnly
    var id: String { rawValue }

    var label: String {
        switch self {
        case .creatorSeller:    return "Creator sellers"
        case .customStudio:     return "Custom cake studios"
        case .orderBook:        return "Order-book bakeries"
        case .occasional:       return "Occasional sellers"
        case .setUpNotSelling:  return "Set up, not selling"
        case .signedUpOnly:     return "Signed up only"
        }
    }

    var summary: String {
        switch self {
        case .creatorSeller:
            return "Sell from their Bakerï link and get paid through checkout. The ICP: Cookies by Steph, Designer Cakes by Karissa."
        case .customStudio:
            return "Quote-led, high-ticket custom work. Uses quotes, deposits and order forms; money mostly moves outside Bakerï."
        case .orderBook:
            return "Run a busy order book in Bakerï but get paid by cash or e-Transfer. Sticky, but low revenue for us today."
        case .occasional:
            return "Took a handful of orders, then went quiet."
        case .setUpNotSelling:
            return "Built listings or a storefront but no orders yet."
        case .signedUpOnly:
            return "Account and nothing else."
        }
    }

    var verdict: (label: String, color: Color) {
        switch self {
        case .creatorSeller:   return ("ICP · find more", DS.success)
        case .customStudio:    return ("Adjacent · convert to checkout", DS.gold)
        case .orderBook:       return ("Keep · not the target", DS.tan)
        case .occasional:      return ("Reactivate or learn why", DS.warning)
        case .setUpNotSelling: return ("Help to first sale", DS.brand)
        case .signedUpOnly:    return ("Not a fit yet", DS.textTertiary)
        }
    }

    var color: Color {
        switch self {
        case .creatorSeller:   return DS.berry
        case .customStudio:    return DS.gold
        case .orderBook:       return DS.brand
        case .occasional:      return DS.mint
        case .setUpNotSelling: return DS.pink
        case .signedUpOnly:    return DS.tan
        }
    }

    var icon: String {
        switch self {
        case .creatorSeller:   return "sparkles"
        case .customStudio:    return "birthday.cake"
        case .orderBook:       return "book.closed"
        case .occasional:      return "clock.arrow.circlepath"
        case .setUpNotSelling: return "storefront"
        case .signedUpOnly:    return "person.crop.circle.dashed"
        }
    }

    static func classify(_ p: CustomerProfile) -> CustomerSegment {
        if p.value_checkout > 0 && p.checkoutShare >= 0.5 { return .creatorSeller }
        let customSignals = p.quotes + p.deposits + p.form_orders
        if customSignals >= 3 || (p.l_custom > 0 && p.avgOrder >= 75 && p.orders_total >= 3) { return .customStudio }
        if p.orders_total >= 10 { return .orderBook }
        if p.orders_total > 0 { return .occasional }
        if p.listings > 0 || p.visits_total > 0 { return .setUpNotSelling }
        return .signedUpOnly
    }
}

struct SegmentStats: Identifiable {
    let segment: CustomerSegment
    let members: [CustomerProfile]
    var id: String { segment.rawValue }

    var count: Int { members.count }
    var value: Double { members.map(\.value_total).reduce(0, +) }
    var value90: Double { members.map(\.value_90).reduce(0, +) }
    var checkout: Double { members.map(\.value_checkout).reduce(0, +) }
    var checkoutShare: Double { value > 0 ? checkout / value : 0 }
    var orders: Int { members.map(\.orders_total).reduce(0, +) }
    var avgOrder: Double { orders > 0 ? value / Double(orders) : 0 }
    var stripeShare: Double { count > 0 ? Double(members.filter(\.stripe_ready).count) / Double(count) : 0 }
    var visits: Int { members.map(\.visits_total).reduce(0, +) }
    var socialShare: Double { visits > 0 ? Double(members.map(\.socialVisits).reduce(0, +)) / Double(visits) : 0 }
    var avgActiveMonths: Double { count > 0 ? Double(members.map(\.active_months).reduce(0, +)) / Double(count) : 0 }
    var repeatBuyers: Int { members.map(\.repeat_buyers).reduce(0, +) }
    var digitalShare: Double { count > 0 ? Double(members.filter { $0.l_digital > 0 }.count) / Double(count) : 0 }
    var customShare: Double { count > 0 ? Double(members.filter { $0.l_custom > 0 || $0.quotes > 0 }.count) / Double(count) : 0 }
    var referredCount: Int { members.filter { $0.referrer != nil }.count }
    var avgFit: Double { count > 0 ? Double(members.map { $0.icpFit.score }.reduce(0, +)) / Double(count) : 0 }

    static func all(_ profiles: [CustomerProfile]) -> [SegmentStats] {
        CustomerSegment.allCases.map { seg in SegmentStats(segment: seg, members: profiles.filter { $0.segment == seg }) }
    }
}

// MARK: - Weekly funnel

struct AcqWeek: Decodable, Identifiable, Hashable {
    let week: String
    let creators_added: Int
    let contacted: Int
    let replied: Int
    let site_visitors: Int
    let signup_views: Int
    let signups: Int
    let plan_views: Int
    let checkout_starts: Int
    let trials: Int
    var abandoned: Int? = nil
    let paid: Int
    let first_checkout_sales: Int
    var id: String { week }
    var date: Date? { CRMDate.day.date(from: week) }
}

enum AcqFunnelStep: String, CaseIterable, Identifiable {
    // Sign-up = completed sign-up (plan started), so there's no separate trial step.
    case creators_added, contacted, replied, site_visitors, plan_views, signups, paid, first_checkout_sales
    var id: String { rawValue }
    var label: String {
        switch self {
        case .creators_added:       return "Creators added to Pipeline"
        case .contacted:            return "Creators emailed"
        case .replied:              return "Replied"
        case .site_visitors:        return "Website visitors"
        case .signups:              return "Signed up"
        case .plan_views:           return "Reached the plan page"
        case .paid:                 return "Paying"
        case .first_checkout_sales: return "First checkout sale"
        }
    }
    /// The admin_drill query for one week of this step (Drill.swift).
    func drill(from: Date, to: Date) -> (metric: String, from: Date?, to: Date?, key: String?) {
        switch self {
        case .creators_added:       return ("crm_added", from, to, nil)
        case .contacted:            return ("crm_contacted", from, to, nil)
        case .replied:              return ("crm_replied", from, to, nil)
        case .site_visitors:        return ("site_visitors", from, to, "raw=1&site_page=1")
        case .plan_views:           return ("site_visitors", from, to, "event=plan_view&raw=1")
        case .signups:              return ("plan_signups", from, to, nil)
        case .paid:                 return ("first_paid", from, to, nil)
        case .first_checkout_sales: return ("first_checkout_sales", from, to, nil)
        }
    }
    func value(_ w: AcqWeek) -> Int {
        switch self {
        case .creators_added:       return w.creators_added
        case .contacted:            return w.contacted
        case .replied:              return w.replied
        case .site_visitors:        return w.site_visitors
        case .signups:              return w.signups
        case .plan_views:           return w.plan_views
        case .paid:                 return w.paid
        case .first_checkout_sales: return w.first_checkout_sales
        }
    }
    var group: String {
        switch self {
        case .creators_added, .contacted, .replied: return "Outreach"
        case .site_visitors, .plan_views, .signups: return "Website"
        case .paid, .first_checkout_sales:          return "Revenue"
        }
    }
}

// MARK: - Roadmap, experiments, interviews

enum AcqPhase: String, CaseIterable, Identifiable {
    case learn, find, reach, convert, measure
    var id: String { rawValue }
    var label: String {
        switch self {
        case .learn:   return "Learn"
        case .find:    return "Find"
        case .reach:   return "Reach"
        case .convert: return "Convert"
        case .measure: return "Measure"
        }
    }
    var hint: String {
        switch self {
        case .learn:   return "Understand who buys and why"
        case .find:    return "Build lists of ICP creators"
        case .reach:   return "Personal outreach"
        case .convert: return "Get them set up and selling"
        case .measure: return "Review weekly, double down"
        }
    }
    var color: Color {
        switch self {
        case .learn:   return DS.berry
        case .find:    return DS.mint
        case .reach:   return DS.pink
        case .convert: return DS.brand
        case .measure: return DS.gold
        }
    }
}

struct RoadmapItem: Codable, Identifiable, Hashable {
    let id: UUID
    var phase: String
    var title: String
    var detail: String?
    var metric: String?
    var owner: String?
    var status: String
    var due_on: String?
    var sort: Int

    var acqPhase: AcqPhase { AcqPhase(rawValue: phase) ?? .learn }
    var isDone: Bool { status == "done" }
    var dueDate: Date? { due_on.flatMap { CRMDate.day.date(from: $0) } }
    var isOverdue: Bool {
        guard !isDone, let d = dueDate else { return false }
        return d < Calendar.current.startOfDay(for: Date())
    }
}

struct AcqExperiment: Codable, Identifiable, Hashable {
    let id: UUID
    var title: String
    var channel: String?
    var hypothesis: String?
    var target: String?
    var status: String
    var started_on: String?
    var ended_on: String?
    var result: String?
    var learnings: String?
    var owner: String?
    var updated_at: String

    static let statuses = ["planned", "running", "done", "stopped"]
    static func statusColor(_ s: String) -> Color {
        switch s {
        case "running": return DS.brand
        case "done":    return DS.success
        case "stopped": return DS.textTertiary
        default:        return DS.gold
        }
    }
}

struct AcqInterview: Codable, Identifiable, Hashable {
    let id: UUID
    var person: String
    var business: String?
    var held_on: String
    var customer_type: String?
    var before_tools: String?
    var pains: String?
    var found_us: String?
    var hangouts: String?
    var would_pay: String?
    var quotes: String?
    var notes: String?
    var author: String?

    /// The interview questions, in the order they're asked.
    static let fields: [(key: String, label: String, prompt: String)] = [
        ("before_tools", "Before Bakerï", "What did they use to take orders and get paid?"),
        ("pains",        "Pains",         "What was annoying, slow or losing them money?"),
        ("found_us",     "How they found us", "Who or what brought them to Bakerï?"),
        ("hangouts",     "Where they hang out", "Accounts, groups, hashtags, markets, teachers"),
        ("would_pay",    "Paying",        "What would they pay for, and what feels too much?"),
        ("quotes",       "In their words", "Phrases worth reusing in our marketing"),
        ("notes",        "Other notes",   ""),
    ]

    func value(_ key: String) -> String? {
        switch key {
        case "before_tools": return before_tools
        case "pains":        return pains
        case "found_us":     return found_us
        case "hangouts":     return hangouts
        case "would_pay":    return would_pay
        case "quotes":       return quotes
        case "notes":        return notes
        default:             return nil
        }
    }
}

struct AcqNote: Codable {
    let key: String
    var body: String
    var updated_by: String?
    var updated_at: String
}

// MARK: - Drill-down (Customer Picture)

/// One filter in a drill-down. Cohorts stack these as you click deeper.
enum CPFacet: Hashable {
    case activity(String)
    case checkout(String)
    case fit(String)
    case source(String)
    case listing(String)
    case city(String)
    case stripe(Bool)
    case referred(Bool)
    case plan(String)

    var label: String {
        switch self {
        case .activity(let v), .checkout(let v), .fit(let v), .source(let v), .city(let v), .plan(let v): return v
        case .listing(let v): return "Sells \(CPFacet.listingLabel(v).lowercased())"
        case .stripe(let on): return on ? "Stripe connected" : "No Stripe"
        case .referred(let on): return on ? "Referred by a vendor" : "Not referred"
        }
    }

    func matches(_ p: CustomerProfile) -> Bool {
        switch self {
        case .activity(let v):  return CPDimension.activity.values(p).contains(v)
        case .checkout(let v):  return CPDimension.checkout.values(p).contains(v)
        case .fit(let v):       return CPDimension.fit.values(p).contains(v)
        case .source(let v):    return p.topSource == v
        case .listing(let v):   return CPDimension.listings.values(p).contains(CPFacet.listingLabel(v))
        case .city(let v):      return (p.location ?? "Unknown") == v
        case .stripe(let on):   return p.stripe_ready == on
        case .referred(let on): return (p.referrer != nil) == on
        case .plan(let v):      return CPDimension.plan.values(p).contains(v)
        }
    }

    static func listingLabel(_ kind: String) -> String {
        switch kind {
        case "digital":   return "Digital"
        case "custom":    return "Custom"
        case "ready_now": return "Ready Now"
        case "preorder":  return "Pre-order"
        case "physical":  return "Shipped"
        default:          return kind
        }
    }
}

/// The ways a cohort can be broken down. Each value is clickable into a facet.
enum CPDimension: String, CaseIterable, Identifiable {
    case segment, activity, checkout, fit, source, listings, city, stripe, referred, plan
    var id: String { rawValue }

    var title: String {
        switch self {
        case .segment:  return "Customer type"
        case .activity: return "Selling activity"
        case .checkout: return "Uses checkout"
        case .fit:      return "ICP fit"
        case .source:   return "Main traffic source"
        case .listings: return "Sells"
        case .city:     return "Location"
        case .stripe:   return "Stripe"
        case .referred: return "How they joined"
        case .plan:     return "Plan"
        }
    }

    /// The group(s) a vendor falls into. Listings can be several at once.
    func values(_ p: CustomerProfile) -> [String] {
        switch self {
        case .segment: return [p.segment.label]
        case .activity:
            guard let d = p.daysSinceOrder else { return ["Never sold"] }
            return [d <= 30 ? "Sold in the last 30 days" : d <= 90 ? "Last sale 31–90 days ago" : "No sale in 90+ days"]
        case .checkout:
            if p.value_total == 0 { return ["No sales yet"] }
            return [p.checkoutShare >= 0.5 ? "Mostly through checkout" : p.value_checkout > 0 ? "Some checkout" : "Never through checkout"]
        case .fit:
            let s = p.icpFit.score
            return [s >= 60 ? "Strong fit (60+)" : s >= 35 ? "Some fit (35–59)" : "Weak fit (under 35)"]
        case .source: return [p.topSource == "—" ? "No storefront visits" : p.topSource]
        case .listings:
            var out: [String] = []
            if p.l_digital > 0 { out.append("Digital") }
            if p.l_custom > 0 { out.append("Custom") }
            if p.l_ready_now > 0 { out.append("Ready Now") }
            if p.l_preorder > 0 { out.append("Pre-order") }
            if p.l_physical > 0 { out.append("Shipped") }
            return out.isEmpty ? ["No listings"] : out
        case .city: return [p.location ?? "Unknown"]
        case .stripe: return [p.stripe_ready ? "Stripe connected" : "No Stripe"]
        case .referred: return [p.referrer != nil ? "Referred by a vendor" : "Not referred"]
        case .plan:
            if p.grandfathered { return ["Grandfathered"] }
            switch p.plan_status {
            case "trialing": return ["On trial"]
            case "active":   return [(p.plan_tier ?? "Paid").capitalized]
            default:         return ["No plan"]
            }
        }
    }

    /// The facet a click on `value` adds. nil for customer type (that opens the type instead).
    func facet(_ value: String) -> CPFacet? {
        switch self {
        case .segment:  return nil
        case .activity: return .activity(value)
        case .checkout: return .checkout(value)
        case .fit:      return .fit(value)
        case .source:   return value == "No storefront visits" ? .source("—") : .source(value)
        case .listings:
            let kind = ["Digital": "digital", "Custom": "custom", "Ready Now": "ready_now",
                        "Pre-order": "preorder", "Shipped": "physical"][value]
            return kind.map { .listing($0) }
        case .city:     return .city(value)
        case .stripe:   return .stripe(value == "Stripe connected")
        case .referred: return .referred(value == "Referred by a vendor")
        case .plan:     return .plan(value)
        }
    }
}

/// A slice of vendors: an optional customer type plus any number of facets.
struct CPQuery: Hashable {
    var segment: CustomerSegment?
    var facets: [CPFacet] = []

    var title: String {
        var parts: [String] = []
        if let segment { parts.append(segment.label) }
        parts += facets.map(\.label)
        return parts.isEmpty ? "All vendors" : parts.joined(separator: " · ")
    }

    func adding(_ f: CPFacet) -> CPQuery {
        var q = self
        if !q.facets.contains(f) { q.facets.append(f) }
        return q
    }

    func matches(_ p: CustomerProfile) -> Bool {
        if let segment, p.segment != segment { return false }
        return facets.allSatisfy { $0.matches(p) }
    }
}

enum CPRoute: Hashable {
    case cohort(CPQuery)
    case vendor(UUID)

    var crumb: String {
        switch self {
        case .cohort(let q): return q.facets.last?.label ?? q.segment?.label ?? "All vendors"
        case .vendor:        return "Vendor"
        }
    }
}

extension CustomerProfile {
    /// Distance on behaviour, for "vendors like this one".
    func distance(to o: CustomerProfile) -> Double {
        func d(_ a: Double, _ b: Double) -> Double { (a - b) * (a - b) }
        let logAvg = { (x: Double) in log10(max(1, x)) / 3 }
        var s = d(checkoutShare, o.checkoutShare) * 2 + d(socialShare, o.socialShare)
        s += d(logAvg(avgOrder), logAvg(o.avgOrder)) + d(min(1, Double(active_months) / 6), min(1, Double(o.active_months) / 6))
        s += d(l_digital > 0 ? 1 : 0, o.l_digital > 0 ? 1 : 0) * 0.5 + d(l_custom > 0 ? 1 : 0, o.l_custom > 0 ? 1 : 0) * 0.5
        s += d(stripe_ready ? 1 : 0, o.stripe_ready ? 1 : 0) * 0.5
        return s.squareRoot()
    }
}
