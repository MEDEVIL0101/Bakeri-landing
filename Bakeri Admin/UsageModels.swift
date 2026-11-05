//
//  UsageModels.swift
//  Bakeri Admin
//
//  Who uses which parts of Bakerï. Decodes admin_feature_usage(): per vendor,
//  per feature use counts (derived from the rows each feature writes) and
//  screen opens logged by the apps into app_events.
//

import SwiftUI

struct UsageSnapshot: Decodable {
    let generated_at: String?
    let vendors: [UsageVendor]
    let daily_screens: [UsageDay]
}

struct UsageCount: Decodable, Hashable {
    let key: String
    let platform: String?
    let n: Int
    let n30: Int
    let last_at: String?

    func count(_ period: UsagePeriod) -> Int { period == .last30 ? n30 : n }
    var lastDate: Date? { CRMDate.parse(last_at) }
}

struct UsageVendor: Decodable, Identifiable, Hashable {
    let id: UUID
    let name: String?
    let slug: String?
    let email: String?
    let joined_at: String?
    let last_app_at: String?
    let app_version: String?
    let last_web_at: String?
    let features: [UsageCount]
    let screens: [UsageCount]

    var displayName: String { name?.isEmpty == false ? name! : (email ?? "Unknown") }
    var lastApp: Date? { CRMDate.parse(last_app_at) }
    var lastWeb: Date? { CRMDate.parse(last_web_at) }

    func seenOnApp(within days: Int) -> Bool { lastApp.map { $0 > .now.addingTimeInterval(-Double(days) * 86_400) } ?? false }
    func seenOnWeb(within days: Int) -> Bool { lastWeb.map { $0 > .now.addingTimeInterval(-Double(days) * 86_400) } ?? false }

    func uses(_ key: String, _ period: UsagePeriod) -> Int {
        features.first { $0.key == key }?.count(period) ?? 0
    }
    func lastUsed(_ key: String) -> Date? { features.first { $0.key == key }?.lastDate }

    /// How many distinct features this vendor used in the period.
    func breadth(_ period: UsagePeriod) -> Int { features.filter { $0.count(period) > 0 }.count }
    func totalUses(_ period: UsagePeriod) -> Int { features.map { $0.count(period) }.reduce(0, +) }
    var lastActive: Date? { ([lastApp, lastWeb] + features.map(\.lastDate)).compactMap { $0 }.max() }
}

struct UsageDay: Decodable, Hashable {
    let day: String
    let platform: String
    let opens: Int
    let people: Int
    var date: Date? { CRMDate.day.date(from: day) }
}

enum UsagePeriod: String, CaseIterable, Identifiable {
    case last30 = "Last 30 days", allTime = "All time"
    var id: String { rawValue }
}

// MARK: - Feature catalogue

enum UsageArea: String, CaseIterable, Identifiable {
    case orders = "Orders & payments", storefront = "Storefront", kitchen = "Kitchen tools",
         marketing = "Marketing", community = "Community & AI", other = "Other"
    var id: String { rawValue }
    var color: Color {
        switch self {
        case .orders:     return DS.brand
        case .storefront: return DS.berry
        case .kitchen:    return DS.gold
        case .marketing:  return DS.mint
        case .community:  return DS.pink
        case .other:      return DS.tan
        }
    }
}

struct UsageFeature: Identifiable, Hashable {
    let key: String
    let label: String
    let icon: String
    let area: UsageArea
    var id: String { key }

    static let catalogue: [UsageFeature] = [
        .init(key: "orders_manual",      label: "Order book",            icon: "book.closed",              area: .orders),
        .init(key: "orders_storefront",  label: "Storefront checkout",   icon: "cart",                     area: .orders),
        .init(key: "quotes",             label: "Custom quotes",         icon: "text.quote",               area: .orders),
        .init(key: "deposits",           label: "Deposits & balances",   icon: "creditcard",               area: .orders),
        .init(key: "form_orders",        label: "Order-form requests",   icon: "list.clipboard",           area: .orders),
        .init(key: "delivery",           label: "Delivery & shipping",   icon: "shippingbox",              area: .orders),
        .init(key: "order_notes",        label: "Private order notes",   icon: "note.text",                area: .orders),
        .init(key: "listing_ready_now",  label: "Ready Now listings",    icon: "bolt",                     area: .storefront),
        .init(key: "listing_preorder",   label: "Pre-order listings",    icon: "calendar.badge.clock",     area: .storefront),
        .init(key: "listing_custom",     label: "Custom listings",       icon: "paintbrush.pointed",       area: .storefront),
        .init(key: "listing_digital",    label: "Digital downloads",     icon: "arrow.down.doc",           area: .storefront),
        .init(key: "listing_physical",   label: "Shipped products",      icon: "shippingbox.and.arrow.backward", area: .storefront),
        .init(key: "listing_other",      label: "Other listings",        icon: "square.grid.2x2",          area: .storefront),
        .init(key: "intake_forms",       label: "Order forms",           icon: "doc.text",                 area: .storefront),
        .init(key: "links",              label: "Link-in-bio links",     icon: "link",                     area: .storefront),
        .init(key: "faqs",               label: "FAQs",                  icon: "questionmark.bubble",      area: .storefront),
        .init(key: "unavailable_dates",  label: "Days off",              icon: "calendar.badge.minus",     area: .storefront),
        .init(key: "schedule",           label: "Baking schedule",       icon: "checklist",                area: .kitchen),
        .init(key: "recipes",            label: "Recipes",               icon: "book",                     area: .kitchen),
        .init(key: "costing",            label: "Ingredient costing",    icon: "dollarsign.circle",        area: .kitchen),
        .init(key: "packaging",          label: "Packaging costs",       icon: "gift",                     area: .kitchen),
        .init(key: "contacts",           label: "Customer list",         icon: "person.crop.circle",       area: .marketing),
        .init(key: "campaigns",          label: "Email campaigns",       icon: "envelope",                 area: .marketing),
        .init(key: "promotions",         label: "Promotions",            icon: "tag",                      area: .marketing),
        .init(key: "referrals",          label: "Refer a baker",         icon: "person.2.wave.2",          area: .marketing),
        .init(key: "community",          label: "Community",             icon: "bubble.left.and.bubble.right", area: .community),
        .init(key: "ai",                 label: "AI assistant",          icon: "sparkles",                 area: .community),
    ]

    static func lookup(_ key: String) -> UsageFeature {
        catalogue.first { $0.key == key }
            ?? .init(key: key, label: Usage.prettify(key), icon: "circle.dashed", area: .other)
    }
}

enum Usage {
    /// Screen keys from the apps ("orders_detail_edit", "profile_and_settings") as readable names.
    static func prettify(_ key: String) -> String {
        if let named = screenNames[key] { return named }
        let words = key.split(whereSeparator: { $0 == "_" || $0 == "-" }).map(String.init)
        var out: [String] = []
        for w in words {
            switch w {
            case "detail": out.append("· detail")
            case "new":    out.append("· new")
            case "edit":   out.append("· edit")
            case "and":    out.append("&")
            default:       out.append(w.prefix(1).uppercased() + w.dropFirst())
            }
        }
        return out.joined(separator: " ").replacingOccurrences(of: " · detail · edit", with: " · edit")
    }

    private static let screenNames: [String: String] = [
        "home": "Home", "market": "Storefront builder", "shop_settings": "Shop settings",
        "past_orders": "Past orders", "my_orders": "My orders", "payment_terminal": "Tap to Pay",
        "financial_overview": "Financial overview", "app_theme": "App theme",
        "profile_and_settings": "Profile & settings", "help_center": "Help Center",
    ]

    struct Adoption: Identifiable {
        let feature: UsageFeature
        let vendors: Int
        let uses: Int
        var id: String { feature.key }
    }

    /// Every catalogue feature (plus any unknown keys seen) with its vendor count and uses.
    static func adoption(_ vendors: [UsageVendor], _ period: UsagePeriod) -> [Adoption] {
        let seen = Set(vendors.flatMap { $0.features.map(\.key) })
        let keys = UsageFeature.catalogue.map(\.key) + seen.subtracting(UsageFeature.catalogue.map(\.key)).sorted()
        return keys.map { key in
            let counts = vendors.map { $0.uses(key, period) }
            return Adoption(feature: .lookup(key), vendors: counts.filter { $0 > 0 }.count, uses: counts.reduce(0, +))
        }
    }

    struct ScreenTotal: Identifiable {
        let key: String
        let ios: Int
        let web: Int
        let people: Int
        var id: String { key }
        var total: Int { ios + web }
    }

    static func screens(_ vendors: [UsageVendor], _ period: UsagePeriod) -> [ScreenTotal] {
        var byKey: [String: (ios: Int, web: Int, people: Set<UUID>)] = [:]
        for v in vendors {
            for s in v.screens where s.count(period) > 0 {
                var e = byKey[s.key] ?? (0, 0, [])
                if s.platform == "web" { e.web += s.count(period) } else { e.ios += s.count(period) }
                e.people.insert(v.id)
                byKey[s.key] = e
            }
        }
        return byKey.map { ScreenTotal(key: $0.key, ios: $0.value.ios, web: $0.value.web, people: $0.value.people.count) }
            .sorted { $0.total > $1.total }
    }
}
