//
//  CustomerDrills.swift
//  Bakeri Admin
//
//  Drill-downs for the Customer Picture (Drill.swift): every figure about a
//  group of vendors opens those vendors, each with their share of the figure.
//

import Foundation

extension SegmentStats {
    /// The vendors behind one of this group's figures, by the figure's label
    /// ("Order value", "Paid through checkout", "Average ICP fit"…).
    func drill(_ label: String, group: String? = nil) -> DrillTarget {
        let name = group ?? segment.label
        let title = "\(name): \(label.lowercased())"
        func rows(_ list: [CustomerProfile], value: (CustomerProfile) -> Double?, sub: (CustomerProfile) -> String) -> [DrillRow] {
            list.map { DrillRow(id: $0.id.uuidString, userId: $0.id, title: $0.displayName, subtitle: sub($0), value: value($0)) }
        }
        let all = members
        let money = { (v: Double) in Intel.money(v) }
        switch label.lowercased() {
        case let l where l.contains("90 days"):
            return .rows(title, rows(all, value: { $0.value_90 }, sub: { "\($0.orders_90) orders in 90 days" }),
                         unit: .money, noun: ("vendor", "vendors"))
        case let l where l.contains("checkout"):
            return .rows(title, rows(all, value: { $0.value_checkout }, sub: { "of \(money($0.value_total)) total" }),
                         note: "Paid through checkout = these amounts ÷ \(money(value)) total order value.",
                         unit: .money, noun: ("vendor", "vendors"))
        case let l where l.contains("average order") || l.contains("avg order"):
            return .rows(title, rows(all, value: { $0.value_total }, sub: { "\($0.orders_total) orders" }),
                         note: "Average order = \(money(value)) ÷ \(orders) orders.", unit: .money, noun: ("vendor", "vendors"))
        case let l where l.contains("order value"):
            return .rows(title, rows(all, value: { $0.value_total }, sub: { "\($0.orders_total) orders" }),
                         unit: .money, noun: ("vendor", "vendors"))
        case let l where l.contains("months"):
            return .rows(title, rows(all, value: { Double($0.active_months) }, sub: { "\($0.orders_total) orders" }),
                         note: "Average = these months ÷ \(count) vendors.", unit: .count, noun: ("vendor", "vendors"))
        case let l where l.contains("repeat"):
            return .rows(title, rows(all.filter { $0.repeat_buyers > 0 }, value: { Double($0.repeat_buyers) }, sub: { "\($0.buyers) buyers" }),
                         note: "Buyers who ordered more than once, per vendor.", unit: .count, noun: ("vendor", "vendors"))
        case let l where l.contains("social"):
            return .rows(title, rows(all.filter { $0.visits_total > 0 }, value: { Double($0.socialVisits) },
                                     sub: { "of \($0.visits_total) visits · IG \($0.v_instagram) · TikTok \($0.v_tiktok) · FB \($0.v_facebook)" }),
                         note: "Visits from social = these ÷ \(visits) storefront visits.", unit: .count, noun: ("vendor", "vendors"))
        case let l where l.contains("visits"):
            return .rows(title, rows(all.filter { $0.visits_total > 0 }, value: { Double($0.visits_total) }, sub: { "\($0.visits_90) in 90 days" }),
                         unit: .count, noun: ("vendor", "vendors"))
        case let l where l.contains("stripe"):
            return .rows(title, rows(all.filter(\.stripe_ready), value: { _ in nil }, sub: { $0.email ?? "" }),
                         note: "\(all.filter(\.stripe_ready).count) of \(count) vendors.", noun: ("vendor", "vendors"))
        case let l where l.contains("digital"):
            return .rows(title, rows(all.filter { $0.l_digital > 0 }, value: { Double($0.l_digital) }, sub: { _ in "digital listings" }),
                         note: "\(all.filter { $0.l_digital > 0 }.count) of \(count) vendors.", unit: .count, noun: ("vendor", "vendors"))
        case let l where l.contains("custom"):
            return .rows(title, rows(all.filter { $0.l_custom > 0 || $0.quotes > 0 }, value: { _ in nil },
                                     sub: { "\($0.l_custom) custom listings · \($0.quotes) quotes" }),
                         note: "\(all.filter { $0.l_custom > 0 || $0.quotes > 0 }.count) of \(count) vendors.", noun: ("vendor", "vendors"))
        case let l where l.contains("referred"):
            return .rows(title, rows(all.filter { $0.referrer != nil }, value: { _ in nil }, sub: { "referred by \($0.referrer ?? "")" }),
                         noun: ("vendor", "vendors"))
        case let l where l.contains("fit"):
            return .rows(title, rows(all, value: { Double($0.icpFit.score) }, sub: { $0.icpFit.reasons.prefix(3).joined(separator: " · ") }),
                         note: "Average = these scores ÷ \(count) vendors.", unit: .count, noun: ("vendor", "vendors"))
        default:
            return .rows(title, rows(all, value: { $0.value_total }, sub: { "\($0.orders_total) orders · \(Intel.money($0.value_total))" }),
                         unit: .none, noun: ("vendor", "vendors"))
        }
    }
}
