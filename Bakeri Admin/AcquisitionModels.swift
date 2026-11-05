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
    let paid: Int
    let first_checkout_sales: Int
    var id: String { week }
    var date: Date? { CRMDate.day.date(from: week) }
}

enum AcqFunnelStep: String, CaseIterable, Identifiable {
    case creators_added, contacted, replied, site_visitors, signups, plan_views, trials, paid, first_checkout_sales
    var id: String { rawValue }
    var label: String {
        switch self {
        case .creators_added:       return "Creators added to Pipeline"
        case .contacted:            return "Creators emailed"
        case .replied:              return "Replied"
        case .site_visitors:        return "Website visitors"
        case .signups:              return "Sign-ups"
        case .plan_views:           return "Reached the plan page"
        case .trials:               return "Started a trial"
        case .paid:                 return "Paying"
        case .first_checkout_sales: return "First checkout sale"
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
        case .trials:               return w.trials
        case .paid:                 return w.paid
        case .first_checkout_sales: return w.first_checkout_sales
        }
    }
    var group: String {
        switch self {
        case .creators_added, .contacted, .replied: return "Outreach"
        case .site_visitors, .signups, .plan_views: return "Website"
        case .trials, .paid, .first_checkout_sales: return "Revenue"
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
