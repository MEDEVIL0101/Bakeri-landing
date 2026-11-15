//
//  SitePromotions.swift
//  Bakeri Admin
//
//  Website → Promotions: what we ran (ads, stories, emails…) with start/end
//  dates, drawn on the traffic graph; clicking a day on the graph shows that
//  day's sources and what was running (site_promotions, admin_site_promotions,
//  admin_site_day — migration 20261114000001). Plan sales appear automatically.
//

import SwiftUI

// MARK: - Model

struct SitePromotion: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let channel: String
    let campaign: String?
    let starts_at: String
    let ends_at: String?
    let spend: Double?
    let notes: String?
    let is_sale: Bool
    let visitors: Int
    let signups: Int

    var starts: Date { SitePromotion.parse(starts_at) ?? Date() }
    var ends: Date? { ends_at.flatMap(SitePromotion.parse) }
    var isRunning: Bool { starts <= Date() && (ends.map { $0 > Date() } ?? true) }
    var color: Color { SitePromotion.color(for: channel) }

    static let channels = ["tiktok", "instagram", "facebook", "email", "partner", "other"]

    static func color(for channel: String) -> Color {
        switch channel {
        case "tiktok": DS.pink
        case "instagram": DS.berry
        case "facebook": DS.brand
        case "email": DS.gold
        case "partner": DS.mint
        case "sale": DS.success
        default: DS.tan
        }
    }

    static func channelName(_ c: String) -> String {
        switch c {
        case "tiktok": "TikTok"
        case "instagram": "Instagram"
        case "facebook": "Facebook"
        default: c.capitalized
        }
    }

    static func parse(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }
}

struct SiteDay: Decodable {
    struct Source: Decodable, Identifiable { var source: String; var visitors: Int; var signups: Int; var id: String { source } }
    struct Campaign: Decodable, Identifiable {
        var campaign: String; var source: String?; var visitors: Int; var signups: Int
        var id: String { campaign + (source ?? "") }
    }
    var day: String
    var visitors = 0, views = 0, signups = 0
    var sources: [Source] = []
    var campaigns: [Campaign] = []
    var promotions: [SitePromotion] = []
}

// MARK: - Promotions list

struct PromotionsCard: View {
    let promotions: [SitePromotion]
    let onChange: () -> Void

    @State private var editing: SitePromotion?
    @State private var adding = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel(text: "Promotions")
                Spacer()
                Button { adding = true } label: { Label("Add promotion", systemImage: "plus") }
                    .buttonStyle(.outline)
            }
            if promotions.isEmpty {
                Text("Nothing ran in this range. Add an ad, story or email with its dates, and give its link a utm_campaign so its visits are counted.")
                    .font(.system(size: 12)).foregroundStyle(DS.textTertiary)
            }
            ForEach(promotions) { p in
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 2).fill(p.color).frame(width: 4, height: 34)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(p.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.textPrimary)
                            if p.isRunning {
                                Text("RUNNING").font(.system(size: 9, weight: .bold)).foregroundStyle(DS.success)
                                    .padding(.horizontal, 5).padding(.vertical, 1)
                                    .background(DS.success.opacity(0.12), in: Capsule())
                            }
                        }
                        Text(subtitle(p)).font(.system(size: 11)).foregroundStyle(DS.textSecondary)
                    }
                    Spacer()
                    if let campaign = p.campaign {
                        let visitors = DrillTarget.query("\(p.name): visitors", "site_visitors", key: "campaign=\(campaign)",
                                                         note: "Everyone whose visit carried the utm_campaign “\(campaign)”.")
                        stat("\(p.visitors)", "visitors").drill(visitors)
                        stat("\(p.signups)", "sign-ups")
                            .drill(.query("\(p.name): sign-ups", "site_visitors", key: "completed=1&session_campaign=\(campaign)",
                                          note: "Completed sign-ups from visits tagged “\(campaign)”."))
                        if let spend = p.spend, spend > 0 {
                            stat(p.visitors > 0 ? String(format: "$%.2f", spend / Double(p.visitors)) : "–", "per visitor")
                                .drill(DrillTarget(title: visitors.title,
                                                   note: String(format: "Cost per visitor = $%.2f spend ÷ these %d visitors.", spend, p.visitors),
                                                   source: visitors.source, noun: visitors.noun))
                        }
                    }
                    if p.is_sale {
                        Text("Plan sale switch above").font(.system(size: 10)).foregroundStyle(DS.textTertiary)
                    } else {
                        Button { editing = p } label: { Image(systemName: "pencil") }.buttonStyle(.borderless)
                    }
                }
                .padding(.vertical, 4)
            }
            if let error { Text(error).font(.system(size: 11)).foregroundStyle(DS.danger) }
        }
        .cardStyle()
        .sheet(item: $editing) { p in PromotionSheet(promotion: p, onDone: onChange) }
        .sheet(isPresented: $adding) { PromotionSheet(promotion: nil, onDone: onChange) }
    }

    private func subtitle(_ p: SitePromotion) -> String {
        let f = Date.FormatStyle().month(.abbreviated).day().hour().minute()
        var parts = [SitePromotion.channelName(p.channel),
                     "\(p.starts.formatted(f)) → \(p.ends.map { $0.formatted(f) } ?? "ongoing")"]
        if let c = p.campaign { parts.append("utm_campaign=\(c)") }
        if let s = p.spend, s > 0 { parts.append(String(format: "$%.2f spent", s)) }
        return parts.joined(separator: " · ")
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(value).font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.textPrimary).monospacedDigit()
            Text(label).font(.system(size: 10)).foregroundStyle(DS.textTertiary)
        }
        .frame(minWidth: 60, alignment: .trailing)
    }
}

// MARK: - Add / edit

private struct PromotionSheet: View {
    let promotion: SitePromotion?
    let onDone: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var channel = "tiktok"
    @State private var campaign = ""
    @State private var starts = Date()
    @State private var hasEnd = false
    @State private var ends = Date().addingTimeInterval(86_400)
    @State private var spend = ""
    @State private var notes = ""
    @State private var errorText: String?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(promotion == nil ? "New promotion" : "Promotion").font(DS.display(20)).tracking(-0.4)
            HStack {
                TextField("Name, e.g. TikTok ad: Black Friday", text: $name).textFieldStyle(.roundedBorder)
                Picker("", selection: $channel) {
                    ForEach(SitePromotion.channels, id: \.self) { Text(SitePromotion.channelName($0)).tag($0) }
                }
                .labelsHidden().frame(width: 140)
            }
            VStack(alignment: .leading, spacing: 3) {
                TextField("Campaign tag (utm_campaign), e.g. bf-2026", text: $campaign).textFieldStyle(.roundedBorder)
                Text("The tag on this promotion's link. Visits carrying it are credited to the promotion.")
                    .font(.system(size: 10)).foregroundStyle(DS.textTertiary)
            }
            HStack {
                DatePicker("Starts", selection: $starts)
                Toggle("Ends", isOn: $hasEnd).toggleStyle(.checkbox).padding(.leading, 12)
                if hasEnd { DatePicker("", selection: $ends, in: starts...).labelsHidden() }
                else { Text("ongoing").font(.system(size: 11)).foregroundStyle(DS.textTertiary) }
            }
            TextField("Spend in dollars (optional)", text: $spend).textFieldStyle(.roundedBorder).frame(width: 220)
            TextField("Notes (optional)", text: $notes).textFieldStyle(.roundedBorder)
            if let errorText { Text(errorText).font(.system(size: 11)).foregroundStyle(DS.danger) }
            HStack {
                if promotion != nil {
                    Button("Delete", role: .destructive) { Task { await delete() } }.buttonStyle(.outline)
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(.outline)
                Button("Save") { Task { await save() } }.keyboardShortcut(.defaultAction).buttonStyle(.ink)
                    .disabled(busy || name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 560)
        .background(DS.pageBg)
        .onAppear {
            guard let p = promotion else { return }
            name = p.name; channel = p.channel; campaign = p.campaign ?? ""; starts = p.starts
            if let e = p.ends { hasEnd = true; ends = e }
            spend = p.spend.map { String(format: "%.2f", $0) } ?? ""; notes = p.notes ?? ""
        }
    }

    private func save() async {
        busy = true
        func v(_ s: String) -> Any { s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? NSNull() : s.trimmingCharacters(in: .whitespacesAndNewlines) }
        let iso = ISO8601DateFormatter()
        let fields: [String: Any] = [
            "name": name.trimmingCharacters(in: .whitespaces), "channel": channel,
            "campaign": campaign.trimmingCharacters(in: .whitespaces).isEmpty ? NSNull() : campaign.trimmingCharacters(in: .whitespaces).lowercased(),
            "starts_at": iso.string(from: starts), "ends_at": hasEnd ? iso.string(from: ends) : NSNull(),
            "spend": Double(spend.replacingOccurrences(of: "$", with: "")) ?? NSNull(), "notes": v(notes),
        ]
        do {
            try await SupabaseAdminService.shared.saveSitePromotion(id: promotion?.id, fields)
            onDone(); dismiss()
        } catch { errorText = "Couldn't save: \(error.localizedDescription)"; busy = false }
    }

    private func delete() async {
        guard let p = promotion else { return }
        do {
            try await SupabaseAdminService.shared.deleteSitePromotion(id: p.id)
            onDone(); dismiss()
        } catch { errorText = "Couldn't delete: \(error.localizedDescription)" }
    }
}

// MARK: - A clicked day

struct SiteDayPanel: View {
    let day: Date
    let onClose: () -> Void

    @State private var data: SiteDay?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(DS.textPrimary)
                if let d = data {
                    HStack(spacing: 4) {
                        Text("\(d.visitors) visitors").drill(site("Visitors", [:]))
                        Text("·")
                        Text("\(d.views) page views").drill(site("Page views", "event=page_view", unit: .count))
                        Text("·")
                        Text("\(d.signups) sign-ups").drill(site("Sign-ups", "event=signup_done&completed=1"))
                    }
                    .font(.system(size: 12)).foregroundStyle(DS.textSecondary)
                }
                Spacer()
                Button { onClose() } label: { Image(systemName: "xmark") }.buttonStyle(.borderless)
            }
            if let error { Text(error).font(.system(size: 11)).foregroundStyle(DS.danger) }
            if let d = data {
                HStack(alignment: .top, spacing: 28) {
                    column("What was running") {
                        if d.promotions.isEmpty { muted("No promotions running.") }
                        ForEach(d.promotions) { p in
                            HStack(spacing: 6) {
                                Circle().fill(p.color).frame(width: 7, height: 7)
                                Text(p.name).font(.system(size: 12)).foregroundStyle(DS.textPrimary)
                            }
                        }
                    }
                    column("Where visitors came from") {
                        if d.sources.isEmpty { muted("No visits.") }
                        let top = max(d.sources.first?.visitors ?? 1, 1)
                        ForEach(d.sources) { s in
                            bar(s.source.capitalized, s.visitors, top, signups: s.signups, color: SitePromotion.color(for: s.source),
                                visitors: site("Visitors from \(s.source.capitalized)", "first_source=\(s.source)"),
                                signedUp: site("Sign-ups from \(s.source.capitalized)", "first_source=\(s.source)&completed=1"))
                        }
                    }
                    column("Campaign tags") {
                        if d.campaigns.isEmpty { muted("No tagged visits.") }
                        let top = max(d.campaigns.first?.visitors ?? 1, 1)
                        ForEach(d.campaigns) { c in
                            bar("\(c.campaign) (\(c.source ?? "?"))", c.visitors, top, signups: c.signups,
                                color: SitePromotion.color(for: c.source ?? ""),
                                visitors: site("Visitors: \(c.campaign)", "first_campaign=\(c.campaign)&first_source=\(c.source ?? "direct")"),
                                signedUp: site("Sign-ups: \(c.campaign)", "first_campaign=\(c.campaign)&first_source=\(c.source ?? "direct")&completed=1"))
                        }
                    }
                }
            } else if error == nil {
                ProgressView().controlSize(.small)
            }
        }
        .padding(14)
        .background(DS.chip.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        .task(id: day) {
            data = nil; error = nil
            do { data = try await SupabaseAdminService.shared.fetchSiteDay(day) }
            catch { self.error = "Couldn't load this day: \(error.localizedDescription)" }
        }
    }

    private func column<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(0.5).foregroundStyle(DS.textTertiary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func muted(_ s: String) -> some View {
        Text(s).font(.system(size: 12)).foregroundStyle(DS.textTertiary)
    }

    /// This day in Toronto, for drill-downs: site visitors matching `key`.
    private func site(_ title: String, _ key: String, unit: DrillTarget.Unit = .none) -> DrillTarget {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Toronto")!
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: day)
        let start = cal.date(from: comps)!
        return .query("\(title), \(day.formatted(.dateTime.month(.abbreviated).day()))", "site_visitors",
                      from: start, to: cal.date(byAdding: .day, value: 1, to: start)!,
                      key: key.isEmpty ? nil : key, unit: unit)
    }

    private func bar(_ label: String, _ n: Int, _ top: Int, signups: Int, color: Color,
                     visitors: DrillTarget, signedUp: DrillTarget) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(label).font(.system(size: 12)).foregroundStyle(DS.textPrimary).lineLimit(1)
                Spacer()
                Text("\(n)").drill(visitors)
                if signups > 0 { Text("·"); Text("\(signups) signed up").drill(signedUp) }
            }
            .font(.system(size: 11, weight: .medium)).foregroundStyle(DS.textSecondary).monospacedDigit()
            GeometryReader { g in
                RoundedRectangle(cornerRadius: 2).fill(color.opacity(0.8))
                    .frame(width: max(3, g.size.width * CGFloat(n) / CGFloat(top)))
            }
            .frame(height: 4)
        }
    }
}
