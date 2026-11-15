//
//  IntelligenceModels.swift
//  Bakeri Admin
//
//  Data + the reasoning behind the Intelligence screen: vendor health scores,
//  ranked signals, a trend forecast with a confidence band, a probability-
//  weighted pipeline and the vendor funnel. Everything here is explainable —
//  each score lists the reasons it was given.
//

import SwiftUI

// MARK: - Snapshot (admin_intelligence RPC)

struct IntelSnapshot: Decodable {
    let generated_at: String
    let vendors: [IntelVendor]
    let weekly: [IntelWeek]
}

struct IntelVendor: Decodable, Identifiable, Hashable {
    let id: UUID
    let name: String?
    let slug: String?
    let email: String?
    let joined_at: String?
    let orders_total: Int
    let orders_30: Int
    let orders_prev30: Int
    let gtv_total: Double
    let gtv_30: Double
    let gtv_prev30: Double
    let last_order_at: String?
    let first_order_at: String?
    let active_listings: Int
    let visits_30: Int
    let visits_prev30: Int
    let carts_30: Int
    let last_app_at: String?
    let last_web_at: String?
    let stripe_ready: Bool
    let plan_tier: String?
    let plan_status: String?
    let grandfathered: Bool
    let customers: Int
    let referrals_made: Int

    var displayName: String { name ?? email ?? "Vendor" }
    var joined: Date? { CRMDate.parse(joined_at) }
    var lastOrder: Date? { CRMDate.parse(last_order_at) }
    var firstOrder: Date? { CRMDate.parse(first_order_at) }
    var lastSeen: Date? { [CRMDate.parse(last_app_at), CRMDate.parse(last_web_at)].compactMap { $0 }.max() }

    var daysSinceOrder: Int? { lastOrder.map { Intel.days(since: $0) } }
    var daysSinceSeen: Int? { lastSeen.map { Intel.days(since: $0) } }
    var ageDays: Int { joined.map { Intel.days(since: $0) } ?? 999 }

    /// Order change vs the previous 30 days, as a fraction (nil when both are zero).
    var orderTrend: Double? {
        guard orders_prev30 > 0 else { return orders_30 > 0 ? 1 : nil }
        return Double(orders_30 - orders_prev30) / Double(orders_prev30)
    }

    /// Average order value per month since their first order.
    var monthlyValue: Double {
        guard let first = firstOrder else { return 0 }
        let months = max(1, Double(Intel.days(since: first)) / 30)
        return gtv_total / months
    }
}

struct IntelWeek: Decodable, Identifiable {
    let week: String
    let orders: Int
    let gtv: Double
    let active_vendors: Int
    let new_vendors: Int
    let visits: Int
    var id: String { week }
    var date: Date { CRMDate.day.date(from: week) ?? Date() }
}

// MARK: - Vendor health

enum HealthStatus: String, CaseIterable {
    case thriving = "Thriving", steady = "Steady", atRisk = "At risk", dormant = "Dormant", new = "New"

    var color: Color {
        switch self {
        case .thriving: return DS.success
        case .steady:   return DS.brand
        case .atRisk:   return DS.warning
        case .dormant:  return DS.textTertiary
        case .new:      return DS.info
        }
    }

    var order: Int { [.atRisk, .thriving, .steady, .new, .dormant].firstIndex(of: self) ?? 9 }
}

struct VendorHealth {
    let score: Int
    let status: HealthStatus
    let reasons: [String]
}

extension IntelVendor {
    /// 0–100: recency of sales (35), momentum (20), engagement (20), storefront traffic (10), setup (15).
    var health: VendorHealth {
        var score = 0.0
        var reasons: [String] = []

        switch daysSinceOrder {
        case .some(let d) where d <= 7:  score += 35; reasons.append("Order in the last week")
        case .some(let d) where d <= 14: score += 28; reasons.append("Order in the last 2 weeks")
        case .some(let d) where d <= 30: score += 18; reasons.append("Last order \(d) days ago")
        case .some(let d) where d <= 60: score += 8;  reasons.append("No orders for \(d) days")
        case .some(let d):                            reasons.append("No orders for \(d) days")
        case .none:                                   reasons.append("No orders yet")
        }

        if let t = orderTrend {
            if t >= 0.2       { score += 20; reasons.append("Orders up \(Intel.pct(t))") }
            else if t > -0.2  { score += 12; reasons.append("Orders steady") }
            else              { score += 4;  reasons.append("Orders down \(Intel.pct(-t))") }
        }

        switch daysSinceSeen {
        case .some(let d) where d <= 7:  score += 20; reasons.append("Active in the app this week")
        case .some(let d) where d <= 30: score += 10; reasons.append("In the app \(d) days ago")
        case .some(let d):                            reasons.append("Not in the app for \(d) days")
        case .none:                                   reasons.append("Never opened the app")
        }

        score += min(10, Double(visits_30) / 3)
        if visits_30 > 0 { reasons.append("\(visits_30) storefront visits this month") }
        if stripe_ready { score += 8 } else { reasons.append("Stripe not connected") }
        if active_listings >= 3 { score += 7 } else if active_listings == 0 { reasons.append("No active products") }

        let s = Int(score.rounded())
        let status: HealthStatus
        if orders_total == 0 && ageDays <= 21 { status = .new }
        else if s >= 70 { status = .thriving }
        else if s >= 45 { status = .steady }
        else if orders_total > 0 && (daysSinceOrder ?? 999) <= 90 { status = .atRisk }
        else { status = .dormant }
        return VendorHealth(score: s, status: status, reasons: reasons)
    }
}

// MARK: - Signals

struct IntelSignal: Identifiable {
    enum Kind { case risk, opportunity, revenue, setup, pipeline, win }
    let id = UUID()
    let kind: Kind
    let title: String
    let detail: String
    /// Estimated monthly order value (or fees) at stake — the ranking key.
    let impact: Double
    let vendorId: UUID?

    var icon: String {
        switch kind {
        case .risk:        return "exclamationmark.triangle.fill"
        case .opportunity: return "lightbulb.fill"
        case .revenue:     return "dollarsign.circle.fill"
        case .setup:       return "wrench.and.screwdriver.fill"
        case .pipeline:    return "person.crop.rectangle.stack.fill"
        case .win:         return "star.fill"
        }
    }

    var color: Color {
        switch kind {
        case .risk:        return DS.danger
        case .opportunity: return DS.gold
        case .revenue:     return DS.success
        case .setup:       return DS.textSecondary
        case .pipeline:    return DS.brand
        case .win:         return DS.success
        }
    }
}

enum Intel {
    static func days(since d: Date) -> Int {
        max(0, Calendar.current.dateComponents([.day], from: d, to: Date()).day ?? 0)
    }

    static func pct(_ f: Double) -> String { "\(Int((f * 100).rounded()))%" }

    static func money(_ v: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "CAD"
        f.maximumFractionDigits = v >= 1000 ? 0 : 2
        return f.string(from: NSNumber(value: v)) ?? "$0"
    }

    /// Bakerï's fee on payments processed through Bakerï checkout (Starter plan).
    static let feeRate = 0.05

    /// Probability that a prospect in each open stage becomes a selling vendor.
    static let stageWinRate: [CRMStage: Double] = [.new: 0.05, .contacted: 0.10, .replied: 0.30, .onboarding: 0.50]

    static func signals(vendors: [IntelVendor], prospects: [CRMProspect]) -> [IntelSignal] {
        var out: [IntelSignal] = []
        for v in vendors {
            let h = v.health
            if v.orders_prev30 >= 3, Double(v.orders_30) <= Double(v.orders_prev30) * 0.5 {
                out.append(IntelSignal(kind: .risk, title: "\(v.displayName): orders down \(pct(1 - Double(v.orders_30) / Double(v.orders_prev30)))",
                    detail: "\(v.orders_30) orders this month vs \(v.orders_prev30) the month before. Check in before they drift away.",
                    impact: max(0, v.gtv_prev30 - v.gtv_30), vendorId: v.id))
            } else if v.orders_total >= 5, let d = v.daysSinceOrder, (21...90).contains(d) {
                out.append(IntelSignal(kind: .risk, title: "\(v.displayName) has gone quiet",
                    detail: "No orders for \(d) days after \(v.orders_total) orders. Usually worth about \(money(v.monthlyValue)) a month.",
                    impact: v.monthlyValue, vendorId: v.id))
            }
            if !v.stripe_ready && v.orders_30 > 0 && v.gtv_30 > 0 {
                out.append(IntelSignal(kind: .revenue, title: "\(v.displayName) is selling without Bakerï checkout",
                    detail: "\(money(v.gtv_30)) in orders this month, but Stripe isn’t connected, so customers can’t pay through Bakerï. About \(money(v.gtv_30 * feeRate)) a month in fees.",
                    impact: v.gtv_30 * feeRate * 4, vendorId: v.id))
            }
            if v.visits_30 >= 10 && v.orders_30 == 0 {
                out.append(IntelSignal(kind: .opportunity, title: "\(v.displayName): \(v.visits_30) visits, no orders",
                    detail: "People are finding the storefront but not ordering\(v.carts_30 > 0 ? " (\(v.carts_30) add-to-carts)" : ""). Check prices, photos and availability.",
                    impact: Double(v.visits_30) * 2, vendorId: v.id))
            }
            if v.active_listings == 0 && v.ageDays >= 7 && v.orders_total == 0 && (v.daysSinceSeen ?? 999) <= 60 {
                out.append(IntelSignal(kind: .setup, title: "\(v.displayName) hasn’t listed a product",
                    detail: "Joined \(v.ageDays) days ago with nothing for sale yet. Offer a hand with setup.",
                    impact: 50, vendorId: v.id))
            }
            if let t = v.orderTrend, t >= 0.5, v.orders_30 >= 5, h.status != .atRisk {
                out.append(IntelSignal(kind: .win, title: "\(v.displayName) is growing fast",
                    detail: "Orders up \(pct(t)) to \(v.orders_30) this month. A good case study or referral ask.",
                    impact: v.gtv_30 - v.gtv_prev30, vendorId: v.id))
            }
        }

        let due = prospects.filter { $0.crmStage.isOpen && $0.isNextStepDue }
        if !due.isEmpty {
            out.append(IntelSignal(kind: .pipeline, title: "\(due.count) prospect follow-up\(due.count == 1 ? "" : "s") due",
                detail: due.prefix(3).map(\.displayName).joined(separator: ", ") + (due.count > 3 ? " and more" : ""),
                impact: Double(due.count) * 100, vendorId: nil))
        }
        let waiting = prospects.filter { $0.crmStage == .onboarding && (Intel.days(since: $0.lastContacted ?? .distantPast) > 7) }
        if !waiting.isEmpty {
            out.append(IntelSignal(kind: .pipeline, title: "\(waiting.count) in Onboarding, no contact in a week",
                detail: "In the Onboarding stage of the Pipeline and nobody has contacted them in a week: "
                    + waiting.prefix(3).map(\.displayName).joined(separator: ", ") + (waiting.count > 3 ? " and more." : "."),
                impact: Double(waiting.count) * 150, vendorId: nil))
        }
        return out.sorted { $0.impact > $1.impact }
    }

    // MARK: Forecast

    struct ForecastPoint: Identifiable {
        let date: Date
        let value: Double
        let low: Double
        let high: Double
        var id: Date { date }
    }

    /// Least-squares trend over the last `window` complete weeks, projected `ahead` weeks
    /// with an 80% band (±1.28σ of the residuals, widening with distance).
    static func forecast(_ weeks: [IntelWeek], window: Int = 12, ahead: Int = 13) -> [ForecastPoint] {
        let complete = Array(weeks.dropLast().suffix(window))
        guard complete.count >= 4, let last = complete.last else { return [] }
        let ys = complete.map(\.gtv)
        let n = Double(ys.count)
        let xs = (0..<ys.count).map(Double.init)
        let mx = xs.reduce(0, +) / n, my = ys.reduce(0, +) / n
        let sxx = xs.map { ($0 - mx) * ($0 - mx) }.reduce(0, +)
        let slope = sxx == 0 ? 0 : zip(xs, ys).map { ($0 - mx) * ($1 - my) }.reduce(0, +) / sxx
        let intercept = my - slope * mx
        let sd = sqrt(zip(xs, ys).map { pow($1 - (intercept + slope * $0), 2) }.reduce(0, +) / max(1, n - 2))
        return (1...ahead).map { h in
            let x = n - 1 + Double(h)
            let v = max(0, intercept + slope * x)
            let spread = 1.28 * sd * sqrt(1 + 1 / n + pow(x - mx, 2) / max(sxx, 1))
            let date = Calendar.current.date(byAdding: .weekOfYear, value: h, to: last.date)!
            return ForecastPoint(date: date, value: v, low: max(0, v - spread), high: v + spread)
        }
    }

    // MARK: Funnel

    struct FunnelStep: Identifiable {
        let label: String
        let count: Int
        var id: String { label }
    }

    static func funnel(vendors: [IntelVendor], prospects: [CRMProspect]) -> [FunnelStep] {
        let open = prospects.filter { $0.crmStage.isOpen && $0.user_id == nil }.count
        return [
            FunnelStep(label: "Interested (pipeline + accounts)", count: open + vendors.count),
            FunnelStep(label: "Signed up", count: vendors.count),
            FunnelStep(label: "Listed a product", count: vendors.filter { $0.active_listings > 0 || $0.orders_total > 0 }.count),
            FunnelStep(label: "Took a first order", count: vendors.filter { $0.orders_total > 0 }.count),
            FunnelStep(label: "Repeat seller (5+ orders)", count: vendors.filter { $0.orders_total >= 5 }.count),
            FunnelStep(label: "Selling this month", count: vendors.filter { $0.orders_30 > 0 }.count),
            FunnelStep(label: "Stripe checkout connected", count: vendors.filter { $0.stripe_ready }.count),
        ]
    }
}

// MARK: - Lead score (CRM)

extension CRMProspect {
    /// 0–100 likelihood-to-convert score: stage, account, intent and freshness.
    var leadScore: Int {
        var s: Double
        switch crmStage {
        case .new:        s = 10
        case .contacted:  s = 15
        case .replied:    s = 45
        case .onboarding: s = 55
        case .won:        return 100
        case .lost:       return 0
        }
        // Fit outweighs everything else: a creator like Steph is worth chasing,
        // a tools-era sign-up mostly isn't.
        switch crmFit {
        case .creator: s += 25
        case .unsure:  break
        case .tools:   s -= 15
        }
        s += Double(fit_checks.count) * 4
        if let f = followers { s += f >= 5_000 ? 8 : f >= 1_000 ? 5 : f >= 300 ? 2 : 0 }
        if !(referred_by ?? "").isEmpty { s += 8 }
        if hasAccount { s += 10 }
        if sources.contains("vendor_application") { s += 5 }
        if !(business_name ?? "").isEmpty { s += 5 }
        if !(phone ?? "").isEmpty { s += 5 }
        if let seen = firstSeen {
            let d = Intel.days(since: seen)
            if d <= 30 { s += 10 } else if d <= 90 { s += 5 }
        }
        if crmStage == .contacted, let c = lastContacted, Intel.days(since: c) > 30 { s -= 5 }
        return Int(min(100, max(0, s)))
    }

    var leadTier: (label: String, color: Color) {
        switch leadScore {
        case 60...: return ("Hot", DS.danger)
        case 35..<60: return ("Warm", DS.warning)
        default: return ("Cold", DS.info)
        }
    }
}
