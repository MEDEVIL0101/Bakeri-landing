//
//  GrowthPartnersView.swift
//  Bakeri Admin
//
//  Community Growth Partners (migration 20261111000002_growth_partners):
//  applications from bakeriapp.com/community-growth-partners.html to approve,
//  waitlist or decline; approved partners with their terms, results and
//  status; and custom commission terms for any referrer (e.g. a vendor on
//  30%). Approve / decline / resend go through the growth-partner-admin edge
//  function (it creates the account and sends the emails); everything else
//  is the admin_* RPCs.
//

import SwiftUI

// MARK: - Models

struct GPApplication: Decodable, Identifiable, Hashable {
    let id: UUID
    let name: String
    let email: String
    let company: String?
    let website: String?
    let instagram: String?
    let tiktok: String?
    let country: String?
    let city: String?
    let audience: String?
    let plan: String?
    let audience_size: String?
    let heard_from: String?
    let referral_code: String?
    let status: String
    let admin_note: String?
    let decided_at: String?
    let partner_user_id: UUID?
    let created_at: String
}

struct GPPartner: Decodable, Identifiable, Hashable {
    let user_id: UUID
    let name: String
    let email: String
    let company: String?
    let country: String?
    let status: String
    let admin_note: String?
    let payouts_ready: Bool
    let created_at: String
    let last_sign_in_at: String?
    let code: String?
    let commission_rate: Double
    let commission_months: Int?
    let referred: Int
    let paying: Int
    let earned_cents: Int
    let leads: Int
    var id: UUID { user_id }
}

struct GPCustomTerm: Decodable, Identifiable, Hashable {
    let user_id: UUID
    let code: String?
    let name: String?
    let email: String?
    let commission_rate: Double
    let commission_months: Int?
    let is_partner: Bool
    var id: UUID { user_id }
}

struct GPReferrer: Decodable, Identifiable, Hashable {
    let user_id: UUID
    let email: String?
    let name: String?
    let code: String?
    let commission_rate: Double
    let commission_months: Int?
    var id: UUID { user_id }
}

struct GPSnapshot: Decodable {
    var applications: [GPApplication] = []
    var partners: [GPPartner] = []
    var custom_terms: [GPCustomTerm] = []
}

// MARK: - Service

@MainActor
enum GrowthPartnersService {
    private static func req(_ path: String, body: [String: Any]) throws -> URLRequest {
        var r = URLRequest(url: URL(string: SupabaseConfig.projectURL + path)!)
        r.httpMethod = "POST"
        r.setValue("Bearer \(SupabaseConfig.serviceRoleKey)", forHTTPHeaderField: "Authorization")
        r.setValue(SupabaseConfig.serviceRoleKey, forHTTPHeaderField: "apikey")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        return r
    }

    private static func send(_ r: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: r)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
                ?? (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["message"] as? String
                ?? String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw NSError(domain: "GrowthPartners", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        return data
    }

    static func rpc(_ name: String, _ body: [String: Any] = [:]) async throws -> Data {
        try await send(try req("/rest/v1/rpc/\(name)", body: body))
    }

    static func admin(_ body: [String: Any]) async throws -> [String: Any] {
        let data = try await send(try req("/functions/v1/growth-partner-admin", body: body))
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    static func load() async throws -> GPSnapshot {
        try JSONDecoder().decode(GPSnapshot.self, from: try await rpc("admin_growth_partners"))
    }

    static func findReferrers(_ q: String) async throws -> [GPReferrer] {
        try JSONDecoder().decode([GPReferrer].self, from: try await rpc("admin_find_referrers", ["p_query": q]))
    }

    /// months nil = no end. Returns the code now in effect.
    static func setTerms(userId: UUID, rate: Double, months: Int?, code: String?, applyExisting: Bool) async throws -> String? {
        let data = try await rpc("admin_set_referrer_terms", [
            "p_user_id": userId.uuidString, "p_rate": rate, "p_months": months as Any? ?? NSNull(),
            "p_code": (code?.isEmpty == false ? code! : NSNull()) as Any, "p_apply_existing": applyExisting,
        ])
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        if (obj["status"] as? String) != "saved" {
            throw NSError(domain: "GrowthPartners", code: 0, userInfo: [NSLocalizedDescriptionKey: (obj["message"] as? String) ?? "Couldn’t save (\(obj["status"] ?? "error"))"])
        }
        return obj["code"] as? String
    }

    static func setStatus(userId: UUID, status: String, note: String?) async throws {
        _ = try await rpc("admin_set_partner_status", ["p_user_id": userId.uuidString, "p_status": status, "p_note": note as Any? ?? NSNull()])
    }
}

// MARK: - Helpers

private let isoParser: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f
}()

private func gpDate(_ s: String?) -> String {
    guard let s else { return "—" }
    let d = isoParser.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    return d?.formatted(date: .abbreviated, time: .omitted) ?? String(s.prefix(10))
}

private func pctText(_ r: Double) -> String {
    let p = (r * 1000).rounded() / 10
    return p == p.rounded() ? "\(Int(p))%" : "\(p)%"
}

private func termText(_ m: Int?) -> String { m.map { "\($0) months" } ?? "No end" }

private func money(_ cents: Int) -> String {
    (Double(cents) / 100).formatted(.currency(code: "USD"))
}

private struct StatusPill: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
    }
}

private func appStatusPill(_ s: String) -> StatusPill {
    switch s {
    case "approved":   return StatusPill(text: "Approved", color: DS.success)
    case "declined":   return StatusPill(text: "Declined", color: DS.textTertiary)
    case "waitlisted": return StatusPill(text: "Waitlist", color: DS.warning)
    default:           return StatusPill(text: "New", color: DS.brand)
    }
}

private func partnerStatusPill(_ s: String) -> StatusPill {
    switch s {
    case "active": return StatusPill(text: "Active", color: DS.success)
    case "paused": return StatusPill(text: "Paused", color: DS.warning)
    default:       return StatusPill(text: "Ended", color: DS.textTertiary)
    }
}

// MARK: - View

struct GrowthPartnersView: View {
    enum Tab: String, CaseIterable { case applications = "Applications", partners = "Partners", terms = "Custom rates" }
    enum AppFilter: String, CaseIterable { case pending = "New", waitlisted = "Waitlist", all = "All" }

    @State private var snap = GPSnapshot()
    @State private var loading = true
    @State private var error: String?
    @State private var tab: Tab = .applications
    @State private var appFilter: AppFilter = .pending
    @State private var selectedApp: UUID?
    @State private var selectedPartner: UUID?

    @State private var approving: GPApplication?
    @State private var inviting = false
    @State private var deciding: (app: GPApplication, action: String)?
    @State private var editingTerms: TermsTarget?
    @State private var findingReferrer = false
    @State private var flash: String?

    struct TermsTarget: Identifiable {
        let userId: UUID; let name: String; let code: String?; let rate: Double; let months: Int?
        var id: UUID { userId }
    }

    private var apps: [GPApplication] {
        snap.applications.filter {
            switch appFilter {
            case .pending: return $0.status == "pending"
            case .waitlisted: return $0.status == "waitlisted"
            case .all: return true
            }
        }
    }

    var body: some View {
        ZStack {
            DS.pageBg.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 20) {
                header
                kpis
                if let error {
                    Text(error).font(.system(size: 12)).foregroundStyle(DS.danger)
                        .frame(maxWidth: .infinity, alignment: .leading).cardStyle(padding: 12)
                }
                if let flash {
                    Text(flash).font(.system(size: 12, weight: .medium)).foregroundStyle(DS.success)
                        .frame(maxWidth: .infinity, alignment: .leading).cardStyle(padding: 12)
                }
                Picker("", selection: $tab) {
                    ForEach(Tab.allCases, id: \.self) { t in
                        Text(t == .applications && pendingCount > 0 ? "\(t.rawValue) (\(pendingCount))" : t.rawValue).tag(t)
                    }
                }
                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 420)

                if loading && snap.applications.isEmpty && snap.partners.isEmpty {
                    HStack { Spacer(); ProgressView(); Spacer() }.padding(.top, 60)
                    Spacer()
                } else {
                    switch tab {
                    case .applications: applicationsPane
                    case .partners: partnersPane
                    case .terms: termsPane
                    }
                }
            }
            .padding(28)
        }
        .task { await load() }
        .sheet(item: $approving) { app in
            ApproveSheet(title: "Approve \(app.name)", subtitle: app.company ?? app.email, showIdentity: false) { rate, months, code, note, _, _, _ in
                var body: [String: Any] = ["action": "approve", "application_id": app.id.uuidString, "rate": rate]
                body["months"] = months ?? NSNull()
                if let code, !code.isEmpty { body["code"] = code }
                if let note, !note.isEmpty { body["note"] = note }
                let r = try await GrowthPartnersService.admin(body)
                await done("Approved \(app.name) — code \(r["code"] as? String ?? "?"). \((r["email_sent"] as? Bool) == true ? "Invite emailed." : "Invite email FAILED — use Resend invite.")")
            }
        }
        .sheet(isPresented: $inviting) {
            ApproveSheet(title: "Invite a partner", subtitle: "Skips the application form. They get the same invite email.", showIdentity: true) { rate, months, code, note, name, email, company in
                var body: [String: Any] = ["action": "approve", "name": name, "email": email, "company": company, "rate": rate]
                body["months"] = months ?? NSNull()
                if let code, !code.isEmpty { body["code"] = code }
                if let note, !note.isEmpty { body["note"] = note }
                let r = try await GrowthPartnersService.admin(body)
                await done("Invited \(name) — code \(r["code"] as? String ?? "?"). \((r["email_sent"] as? Bool) == true ? "Invite emailed." : "Invite email FAILED — use Resend invite.")")
            }
        }
        .sheet(isPresented: Binding(get: { deciding != nil }, set: { if !$0 { deciding = nil } })) {
            if let d = deciding {
                DecideSheet(app: d.app, action: d.action) { note, sendEmail in
                    let r = try await GrowthPartnersService.admin(["action": d.action, "application_id": d.app.id.uuidString, "note": note, "send_email": sendEmail])
                    let emailed = (r["email_sent"] as? Bool) == true ? " Email sent." : ""
                    await done("\(d.action == "decline" ? "Declined" : "Waitlisted") \(d.app.name).\(emailed)")
                }
            }
        }
        .sheet(item: $editingTerms) { t in
            TermsSheet(target: t) { rate, months, code, applyExisting in
                let newCode = try await GrowthPartnersService.setTerms(userId: t.userId, rate: rate, months: months, code: code, applyExisting: applyExisting)
                await done("Saved \(t.name): \(pctText(rate)), \(termText(months)), code \(newCode ?? "—").")
            }
        }
        .sheet(isPresented: $findingReferrer) {
            FindReferrerSheet { r in
                findingReferrer = false
                editingTerms = TermsTarget(userId: r.user_id, name: r.name ?? r.email ?? "Referrer", code: r.code, rate: r.commission_rate, months: r.commission_months)
            }
        }
    }

    private var pendingCount: Int { snap.applications.filter { $0.status == "pending" }.count }

    private func load() async {
        loading = true
        do { snap = try await GrowthPartnersService.load(); error = nil }
        catch { self.error = error.localizedDescription }
        loading = false
    }

    private func done(_ message: String) async {
        flash = message
        await load()
    }

    // MARK: Header + KPIs

    private var header: some View {
        HStack(alignment: .center) {
            PageTitle(title: "Growth Partners", subtitle: "Community Growth Partner applications, partners and custom referral rates")
            Spacer()
            Button { findingReferrer = true } label: { Label("Custom rate for a vendor", systemImage: "percent") }.buttonStyle(.outline)
            Button { inviting = true } label: { Label("Invite partner", systemImage: "plus") }.buttonStyle(.ink)
            Button { Task { await load() } } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.outline)
        }
    }

    /// A partner as a drill-down row (partners aren't users: no dossier link).
    private func partnerRow(_ p: GPPartner) -> DrillRow {
        DrillRow(id: p.user_id.uuidString, title: p.company.map { "\(p.name) · \($0)" } ?? p.name,
                 subtitle: "\(p.code ?? "no code") · \(p.referred) referred · \(p.paying) paying · \(p.payouts_ready ? "payouts set up" : "no payouts yet")",
                 at: gpParse(p.created_at))
    }
    private func gpParse(_ s: String) -> Date? {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }

    private var kpis: some View {
        let active = snap.partners.filter { $0.status == "active" }
        return HStack(spacing: 14) {
            KPICard(title: "New applications", value: "\(pendingCount)", subtitle: "\(snap.applications.filter { $0.status == "waitlisted" }.count) on the waitlist", icon: "tray.full", iconColor: DS.brand,
                    drill: .rows("Applications", snap.applications.filter { $0.status == "pending" }.map {
                        let a = $0
                        return DrillRow(id: a.id.uuidString, title: a.company.map { "\(a.name) · \($0)" } ?? a.name,
                                        subtitle: [a.status.capitalized, a.email, a.instagram, a.audience_size].compactMap { $0 }.joined(separator: " · "),
                                        at: gpParse(a.created_at))
                    }, noun: ("application", "applications")))
            KPICard(title: "Active partners", value: "\(active.count)", subtitle: "\(snap.partners.filter { $0.payouts_ready }.count) with payouts set up", icon: "person.2.wave.2", iconColor: DS.success,
                    drill: .rows("Active partners", active.map(partnerRow), noun: ("partner", "partners")))
            KPICard(title: "Vendors referred", value: "\(snap.partners.reduce(0) { $0 + $1.referred })", subtitle: "\(snap.partners.reduce(0) { $0 + $1.paying }) paying now", icon: "storefront", iconColor: DS.gold,
                    drill: .query("Vendors referred by Growth Partners", "referrals", key: "partners", noun: ("vendor", "vendors")))
            KPICard(title: "Partner commission", value: money(snap.partners.reduce(0) { $0 + $1.earned_cents }), subtitle: "Earned all time", icon: "dollarsign.circle", iconColor: DS.info,
                    drill: .query("Partner commission", "referral_earnings", key: "partners", unit: .money, noun: ("commission", "commissions")))
            KPICard(title: "Custom rates", value: "\(snap.custom_terms.count)", subtitle: "Referrers not on 20% / no end", icon: "percent", iconColor: DS.warning,
                    drill: .rows("Custom rates", snap.custom_terms.map {
                        DrillRow(id: $0.user_id.uuidString, userId: $0.is_partner ? nil : $0.user_id, title: $0.name ?? $0.email ?? "Referrer",
                                 subtitle: "\($0.code ?? "no code") · \(pctText($0.commission_rate)) · \(termText($0.commission_months))\($0.is_partner ? " · Growth Partner" : "")")
                    }, noun: ("referrer", "referrers")))
        }
    }

    // MARK: Applications

    private var applicationsPane: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 10) {
                Picker("", selection: $appFilter) {
                    ForEach(AppFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 260)
                if apps.isEmpty {
                    Text(appFilter == .pending ? "No new applications." : "Nothing here.")
                        .font(.system(size: 13)).foregroundStyle(DS.textTertiary).padding(.top, 20)
                    Spacer()
                } else {
                    List(apps, selection: $selectedApp) { a in
                        HStack(spacing: 10) {
                            InitialsAvatar(name: a.name, size: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(a.name).font(.system(size: 13, weight: .semibold))
                                Text([a.company, a.email].compactMap { $0 }.joined(separator: " · "))
                                    .font(.system(size: 11)).foregroundStyle(DS.textTertiary).lineLimit(1)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 3) {
                                appStatusPill(a.status)
                                Text(gpDate(a.created_at)).font(.system(size: 10.5)).foregroundStyle(DS.textTertiary)
                            }
                        }
                        .padding(.vertical, 4)
                        .tag(a.id)
                    }
                    .listStyle(.inset)
                }
            }
            .frame(minWidth: 340, idealWidth: 420, maxWidth: 520)

            Group {
                if let id = selectedApp, let a = snap.applications.first(where: { $0.id == id }) {
                    applicationDetail(a)
                } else {
                    EmptyDetailView(icon: "person.badge.plus", message: "Select an application")
                }
            }
            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func applicationDetail(_ a: GPApplication) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(a.name).font(DS.display(22)).foregroundStyle(DS.textPrimary)
                        Text(a.email).font(.system(size: 13)).foregroundStyle(DS.textSecondary).textSelection(.enabled)
                    }
                    Spacer()
                    appStatusPill(a.status)
                }
                if a.status == "pending" || a.status == "waitlisted" {
                    HStack(spacing: 8) {
                        Button("Approve…") { approving = a }.buttonStyle(.ink)
                        if a.status == "pending" { Button("Waitlist…") { deciding = (a, "waitlist") }.buttonStyle(.outline) }
                        Button("Decline…") { deciding = (a, "decline") }.buttonStyle(.outline)
                    }
                } else if a.status == "approved" {
                    Text("Approved \(gpDate(a.decided_at)). Manage them under Partners.").font(.system(size: 12)).foregroundStyle(DS.textSecondary)
                } else {
                    HStack(spacing: 8) {
                        Text("Declined \(gpDate(a.decided_at)).").font(.system(size: 12)).foregroundStyle(DS.textSecondary)
                        Button("Approve anyway…") { approving = a }.buttonStyle(.outline)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    field("Company / brand", a.company)
                    field("Website", a.website, link: a.website.map { $0.hasPrefix("http") ? $0 : "https://\($0)" })
                    field("Instagram", a.instagram, link: a.instagram.map { "https://instagram.com/\($0.replacingOccurrences(of: "@", with: ""))" })
                    field("TikTok", a.tiktok, link: a.tiktok.map { "https://tiktok.com/@\($0.replacingOccurrences(of: "@", with: ""))" })
                    field("Location", [a.city, a.country].compactMap { $0 }.joined(separator: ", ").nilIfEmpty)
                    field("Reach", a.audience_size)
                    field("Heard from", a.heard_from)
                    field("Referred by code", a.referral_code)
                    field("Applied", gpDate(a.created_at))
                }
                .cardStyle(padding: 16)

                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(text: "Who they’d introduce Bakerï to")
                    Text(a.audience ?? "—").font(.system(size: 13)).textSelection(.enabled)
                    if let plan = a.plan, !plan.isEmpty {
                        SectionLabel(text: "How they’d share it").padding(.top, 6)
                        Text(plan).font(.system(size: 13)).textSelection(.enabled)
                    }
                    if let note = a.admin_note, !note.isEmpty {
                        SectionLabel(text: "Admin note").padding(.top, 6)
                        Text(note).font(.system(size: 13)).foregroundStyle(DS.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardStyle(padding: 16)
            }
            .padding(.leading, 18)
        }
    }

    @ViewBuilder
    private func field(_ label: String, _ value: String?, link: String? = nil) -> some View {
        if let value, !value.isEmpty {
            HStack(alignment: .firstTextBaseline) {
                Text(label).font(.system(size: 12)).foregroundStyle(DS.textTertiary).frame(width: 130, alignment: .leading)
                if let link, let url = URL(string: link) {
                    Link(value, destination: url).font(.system(size: 13))
                } else {
                    Text(value).font(.system(size: 13)).textSelection(.enabled)
                }
                Spacer()
            }
        }
    }

    // MARK: Partners

    private var partnersPane: some View {
        HSplitView {
            Group {
                if snap.partners.isEmpty {
                    VStack { Text("No partners yet. Approve an application or invite someone.").font(.system(size: 13)).foregroundStyle(DS.textTertiary).padding(.top, 20); Spacer() }
                } else {
                    List(snap.partners, selection: $selectedPartner) { p in
                        HStack(spacing: 10) {
                            InitialsAvatar(name: p.name, size: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.company.map { "\(p.name) · \($0)" } ?? p.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                                Text("\(p.code ?? "no code") · \(pctText(p.commission_rate)) · \(termText(p.commission_months))")
                                    .font(.system(size: 11)).foregroundStyle(DS.textTertiary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 3) {
                                partnerStatusPill(p.status)
                                Text("\(p.paying)/\(p.referred) paying").font(.system(size: 10.5)).foregroundStyle(DS.textTertiary)
                                    .drill(.query("\(p.name): vendors referred", "referrals", key: p.user_id.uuidString, noun: ("vendor", "vendors")))
                            }
                        }
                        .padding(.vertical, 4)
                        .tag(p.user_id)
                    }
                    .listStyle(.inset)
                }
            }
            .frame(minWidth: 340, idealWidth: 440, maxWidth: 560)

            Group {
                if let id = selectedPartner, let p = snap.partners.first(where: { $0.user_id == id }) {
                    partnerDetail(p)
                } else {
                    EmptyDetailView(icon: "person.2.wave.2", message: "Select a partner")
                }
            }
            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func partnerDetail(_ p: GPPartner) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(p.name).font(DS.display(22)).foregroundStyle(DS.textPrimary)
                        Text([p.company, p.email].compactMap { $0 }.joined(separator: " · ")).font(.system(size: 13)).foregroundStyle(DS.textSecondary).textSelection(.enabled)
                    }
                    Spacer()
                    partnerStatusPill(p.status)
                }
                HStack(spacing: 8) {
                    Button("Edit terms…") {
                        editingTerms = TermsTarget(userId: p.user_id, name: p.name, code: p.code, rate: p.commission_rate, months: p.commission_months)
                    }.buttonStyle(.ink)
                    Button("Resend invite") {
                        Task {
                            do { _ = try await GrowthPartnersService.admin(["action": "resend_invite", "user_id": p.user_id.uuidString]); await done("Sent a new sign-in link to \(p.email).") }
                            catch { self.error = error.localizedDescription }
                        }
                    }.buttonStyle(.outline)
                    if p.status == "active" {
                        Button("Pause") { setStatus(p, "paused") }.buttonStyle(.outline)
                    } else {
                        Button("Reactivate") { setStatus(p, "active") }.buttonStyle(.outline)
                    }
                    if p.status != "ended" { Button("End partnership") { setStatus(p, "ended") }.buttonStyle(.outline) }
                }

                HStack(spacing: 12) {
                    KPICard(title: "Referred", value: "\(p.referred)", subtitle: "\(p.paying) paying", icon: "storefront", iconColor: DS.gold,
                            drill: .query("\(p.name): vendors referred", "referrals", key: p.user_id.uuidString, noun: ("vendor", "vendors")))
                    KPICard(title: "Earned", value: money(p.earned_cents), subtitle: "All time", icon: "dollarsign.circle", iconColor: DS.success,
                            drill: .query("\(p.name): commission", "referral_earnings", key: p.user_id.uuidString, unit: .money, noun: ("commission", "commissions")))
                    KPICard(title: "Outreach", value: "\(p.leads)", subtitle: "Shops on their list", icon: "envelope", iconColor: DS.brand,
                            drill: .query("\(p.name): outreach list", "partner_leads", key: p.user_id.uuidString, noun: ("shop", "shops")))
                }

                VStack(alignment: .leading, spacing: 10) {
                    field("Code", p.code)
                    field("Rate", pctText(p.commission_rate))
                    field("Term per vendor", termText(p.commission_months))
                    field("Payouts", p.payouts_ready ? "Stripe set up" : "Not set up yet")
                    field("Country", p.country)
                    field("Partner since", gpDate(p.created_at))
                    field("Last sign-in", p.last_sign_in_at.map(gpDate) ?? "Never signed in")
                    field("Partner link", p.code.map { "https://bakeriapp.com/?ref=\($0)" })
                    field("Admin note", p.admin_note)
                }
                .cardStyle(padding: 16)

                Text("Pausing stops new commission (sign-ups and plan payments while paused don’t earn). Earnings already made still pay out. Ending is the same, permanently, and the partner sees a notice in their dashboard.")
                    .font(.system(size: 11)).foregroundStyle(DS.textTertiary)
            }
            .padding(.leading, 18)
        }
    }

    private func setStatus(_ p: GPPartner, _ status: String) {
        Task {
            do { try await GrowthPartnersService.setStatus(userId: p.user_id, status: status, note: nil); await done("\(p.name) is now \(status).") }
            catch { self.error = error.localizedDescription }
        }
    }

    // MARK: Custom rates

    private var termsPane: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Every referrer — vendor or partner — earns 20% for as long as each vendor pays, unless set here. A new rate applies to vendors they refer from now on; tick “apply to existing” when saving to move their current referrals too.")
                .font(.system(size: 12)).foregroundStyle(DS.textSecondary)
            if snap.custom_terms.isEmpty {
                Text("No custom rates yet. Use “Custom rate for a vendor” to give someone (e.g. a creator) a higher rate.")
                    .font(.system(size: 13)).foregroundStyle(DS.textTertiary).padding(.top, 12)
                Spacer()
            } else {
                List(snap.custom_terms) { t in
                    HStack(spacing: 12) {
                        InitialsAvatar(name: t.name ?? "?", size: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.name ?? "—").font(.system(size: 13, weight: .semibold))
                            Text([t.code, t.email].compactMap { $0 }.joined(separator: " · ")).font(.system(size: 11)).foregroundStyle(DS.textTertiary)
                        }
                        Spacer()
                        if t.is_partner { StatusPill(text: "Partner", color: DS.brand) } else { StatusPill(text: "Vendor", color: DS.gold) }
                        Text(pctText(t.commission_rate)).font(.system(size: 13, weight: .semibold)).frame(width: 60, alignment: .trailing)
                        Text(termText(t.commission_months)).font(.system(size: 12)).foregroundStyle(DS.textSecondary).frame(width: 90, alignment: .trailing)
                        Button("Edit") {
                            editingTerms = TermsTarget(userId: t.user_id, name: t.name ?? "Referrer", code: t.code, rate: t.commission_rate, months: t.commission_months)
                        }.buttonStyle(.outline)
                    }
                    .padding(.vertical, 4)
                }
                .listStyle(.inset)
            }
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

// MARK: - Sheets

/// Rate %, term in months (blank = no end), optional code.
private struct TermsFields: View {
    @Binding var ratePct: String
    @Binding var months: String
    @Binding var code: String
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                SectionLabel(text: "Commission %")
                TextField("20", text: $ratePct).textFieldStyle(.roundedBorder).frame(width: 90)
            }
            VStack(alignment: .leading, spacing: 4) {
                SectionLabel(text: "Months per vendor")
                TextField("No end", text: $months).textFieldStyle(.roundedBorder).frame(width: 110)
            }
            VStack(alignment: .leading, spacing: 4) {
                SectionLabel(text: "Code")
                TextField("Auto from name", text: $code).textFieldStyle(.roundedBorder).frame(width: 160)
            }
        }
    }
}

private func parseTerms(_ ratePct: String, _ months: String) -> (Double, Int?)? {
    guard let r = Double(ratePct.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "%", with: "")), r > 0, r <= 90 else { return nil }
    let m = months.trimmingCharacters(in: .whitespaces)
    if m.isEmpty { return (r / 100, nil) }
    guard let mi = Int(m), (1...120).contains(mi) else { return nil }
    return (r / 100, mi)
}

private struct ApproveSheet: View {
    let title: String
    let subtitle: String
    let showIdentity: Bool
    /// rate, months, code, note, name, email, company
    let onSubmit: (Double, Int?, String?, String?, String, String, String) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var ratePct = "20"
    @State private var months = "12"
    @State private var code = ""
    @State private var note = ""
    @State private var name = ""
    @State private var email = ""
    @State private var company = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageTitle(title: title, subtitle: subtitle)
            if showIdentity {
                HStack(spacing: 12) {
                    TextField("Name", text: $name).textFieldStyle(.roundedBorder)
                    TextField("Email", text: $email).textFieldStyle(.roundedBorder)
                }
                TextField("Company or brand (optional)", text: $company).textFieldStyle(.roundedBorder)
            }
            TermsFields(ratePct: $ratePct, months: $months, code: $code)
            Text("Standard is 20% with no end. Leave months blank for “as long as they pay”. Leave code blank to make one from their brand or name.")
                .font(.system(size: 11)).foregroundStyle(DS.textTertiary)
            TextField("Private note (optional)", text: $note).textFieldStyle(.roundedBorder)
            if let error { Text(error).font(.system(size: 12)).foregroundStyle(DS.danger) }
            HStack {
                Text("Creates their partner account and emails a one-time link to set a password.").font(.system(size: 11)).foregroundStyle(DS.textTertiary)
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(.outline)
                Button(busy ? "Approving…" : "Approve & send invite") {
                    guard let (rate, m) = parseTerms(ratePct, months) else { error = "Rate must be 1–90 and months 1–120 (or blank)."; return }
                    if showIdentity && (name.trimmingCharacters(in: .whitespaces).isEmpty || !email.contains("@")) { error = "Name and email are needed."; return }
                    busy = true; error = nil
                    Task {
                        do {
                            try await onSubmit(rate, m, code.trimmingCharacters(in: .whitespaces), note, name.trimmingCharacters(in: .whitespaces), email.trimmingCharacters(in: .whitespaces).lowercased(), company.trimmingCharacters(in: .whitespaces))
                            dismiss()
                        } catch { self.error = error.localizedDescription; busy = false }
                    }
                }
                .buttonStyle(.ink).disabled(busy)
            }
        }
        .padding(24)
        .frame(width: 560)
    }
}

private struct DecideSheet: View {
    let app: GPApplication
    let action: String
    let onSubmit: (String, Bool) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    @State private var sendEmail = true
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageTitle(title: action == "decline" ? "Decline \(app.name)" : "Waitlist \(app.name)", subtitle: app.email)
            TextField("Private note (optional)", text: $note).textFieldStyle(.roundedBorder)
            Toggle(action == "decline" ? "Email them a polite “not right now” (points to the vendor Referral Program)" : "Email them that they’re on the waitlist", isOn: $sendEmail)
                .font(.system(size: 12.5))
            if let error { Text(error).font(.system(size: 12)).foregroundStyle(DS.danger) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(.outline)
                Button(busy ? "Saving…" : (action == "decline" ? "Decline" : "Add to waitlist")) {
                    busy = true; error = nil
                    Task {
                        do { try await onSubmit(note, sendEmail); dismiss() }
                        catch { self.error = error.localizedDescription; busy = false }
                    }
                }
                .buttonStyle(.ink).disabled(busy)
            }
        }
        .padding(24)
        .frame(width: 480)
    }
}

private struct TermsSheet: View {
    let target: GrowthPartnersView.TermsTarget
    let onSubmit: (Double, Int?, String?, Bool) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var ratePct = ""
    @State private var months = ""
    @State private var code = ""
    @State private var applyExisting = false
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageTitle(title: "Referral terms · \(target.name)", subtitle: target.code.map { "Current code \($0)" } ?? "No code yet — one is made on save")
            TermsFields(ratePct: $ratePct, months: $months, code: $code)
            Toggle("Apply to vendors they’ve already referred too", isOn: $applyExisting).font(.system(size: 12.5))
            Text("Changing the code breaks links that use the old one. Leave it as is unless they asked.").font(.system(size: 11)).foregroundStyle(DS.textTertiary)
            if let error { Text(error).font(.system(size: 12)).foregroundStyle(DS.danger) }
            HStack {
                Button("Reset to standard (20%, no end)") { ratePct = "20"; months = "" }.buttonStyle(.outline)
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(.outline)
                Button(busy ? "Saving…" : "Save terms") {
                    guard let (rate, m) = parseTerms(ratePct, months) else { error = "Rate must be 1–90 and months 1–120 (or blank)."; return }
                    let newCode = code.trimmingCharacters(in: .whitespaces)
                    busy = true; error = nil
                    Task {
                        do { try await onSubmit(rate, m, newCode == (target.code ?? "") ? nil : newCode, applyExisting); dismiss() }
                        catch { self.error = error.localizedDescription; busy = false }
                    }
                }
                .buttonStyle(.ink).disabled(busy)
            }
        }
        .padding(24)
        .frame(width: 560)
        .onAppear {
            let p = (target.rate * 1000).rounded() / 10
            ratePct = p == p.rounded() ? "\(Int(p))" : "\(p)"
            months = target.months.map(String.init) ?? ""
            code = target.code ?? ""
        }
    }
}

private struct FindReferrerSheet: View {
    let onPick: (GPReferrer) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [GPReferrer] = []
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PageTitle(title: "Custom rate for a vendor", subtitle: "Search by shop name, email or referral code")
            TextField("e.g. Guelph Cakes", text: $query).textFieldStyle(.roundedBorder)
                .onSubmit { search() }
                .onChange(of: query) { _, _ in search() }
            if let error { Text(error).font(.system(size: 12)).foregroundStyle(DS.danger) }
            List(results) { r in
                Button { onPick(r) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.name ?? "—").font(.system(size: 13, weight: .semibold))
                            Text([r.code, r.email].compactMap { $0 }.joined(separator: " · ")).font(.system(size: 11)).foregroundStyle(DS.textTertiary)
                        }
                        Spacer()
                        Text("\(pctText(r.commission_rate)) · \(termText(r.commission_months))").font(.system(size: 12)).foregroundStyle(DS.textSecondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .frame(minHeight: 240)
            HStack { Spacer(); Button("Close") { dismiss() }.buttonStyle(.outline) }
        }
        .padding(24)
        .frame(width: 560, height: 440)
    }

    private func search() {
        let q = query
        guard q.trimmingCharacters(in: .whitespaces).count >= 2 else { results = []; return }
        Task {
            do {
                let r = try await GrowthPartnersService.findReferrers(q)
                if q == query { results = r; error = nil }
            } catch { self.error = error.localizedDescription }
        }
    }
}
