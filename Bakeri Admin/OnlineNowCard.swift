//
//  OnlineNowCard.swift
//  Bakeri Admin
//
//  Dashboard: who's online right now, in the web app and in the iPhone app
//  (Harvey 2026-11-02). Web = web_presence (the web app beats about once a
//  minute while a tab is open and visible); iPhone = user_presence (30 s
//  heartbeat). Online = a beat in the last 3 minutes. Loads on its own and
//  refreshes every 30 seconds.
//

import SwiftUI

struct OnlineNowCard: View {
    var onOpenUser: ((UUID) -> Void)? = nil
    @Environment(\.adminOpenUser) private var adminOpenUser

    private struct Person: Identifiable {
        let id: UUID
        let name: String
        let detail: String
        let lastSeen: Date
    }

    @State private var web: [Person] = []
    @State private var app: [Person] = []
    @State private var loaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                SectionLabel(text: "Online Now")
                Spacer()
                if loaded {
                    Text("\(web.count + app.count) online · updates every 30s")
                        .font(.system(size: 11)).foregroundStyle(DS.textTertiary)
                } else {
                    ProgressView().scaleEffect(0.6)
                }
            }
            HStack(alignment: .top, spacing: 16) {
                column(title: "Web app", icon: "globe", color: DS.info, people: web)
                column(title: "iPhone app", icon: "iphone", color: DS.brand, people: app)
            }
        }
        .task {
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
    }

    private func column(title: String, icon: String, color: Color, people: [Person]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 13)).foregroundStyle(color)
                Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(DS.textSecondary)
                Spacer()
                Text("\(people.count)")
                    .font(.system(size: 28, weight: .bold, design: .default))
                    .foregroundStyle(DS.textPrimary)
            }
            if people.isEmpty {
                Text(loaded ? "Nobody right now" : " ")
                    .font(.system(size: 12)).foregroundStyle(DS.textTertiary)
            } else {
                VStack(spacing: 0) {
                    ForEach(people) { p in
                        Button { (onOpenUser ?? adminOpenUser)?(p.id) } label: {
                            HStack(spacing: 8) {
                                Circle().fill(DS.success).frame(width: 7, height: 7)
                                if StarredUsers.shared.contains(p.id) {
                                    Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(DS.gold)
                                }
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(p.name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(DS.textPrimary).lineLimit(1)
                                    Text(p.detail).font(.system(size: 11)).foregroundStyle(DS.textTertiary).lineLimit(1)
                                }
                                Spacer()
                                Text(ago(p.lastSeen)).font(.system(size: 11)).foregroundStyle(DS.textTertiary)
                            }
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(onOpenUser == nil && adminOpenUser == nil)
                        if p.id != people.last?.id { Divider() }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func ago(_ d: Date) -> String {
        let s = max(0, Int(Date().timeIntervalSince(d)))
        return s < 60 ? "just now" : "\(s / 60)m ago"
    }

    private func load() async {
        let api = SupabaseAdminService.shared
        async let webFetch = api.fetchWebPresence()
        async let appFetch = api.fetchPresence()
        async let partnerFetch = api.fetchGrowthPartnerIds()
        // Growth Partners aren't app users, so they aren't listed here.
        let partners = (try? await partnerFetch) ?? []
        let webMap = ((try? await webFetch) ?? [:]).filter { !partners.contains($0.key) }
        let appMap = ((try? await appFetch) ?? [:]).filter { !partners.contains($0.key) }
        let now = Date()
        let webOnline = webMap.filter { now.timeIntervalSince($0.value) < AdminUser.onlineWindow }
        let appOnline = appMap.filter { now.timeIntervalSince($0.value.lastSeenAt) < AdminUser.onlineWindow }
        let ids = Array(Set(webOnline.keys).union(appOnline.keys))

        var names: [UUID: (name: String, detail: String)] = [:]
        if !ids.isEmpty {
            async let profilesFetch = api.fetchProfilesForUsers(ids)
            async let authFetch = api.fetchAuthUsers()
            let profiles = (try? await profilesFetch) ?? [:]
            let emails = Dictionary(((try? await authFetch) ?? []).map { ($0.id, $0.email ?? "") }, uniquingKeysWith: { a, _ in a })
            for id in ids {
                let p = profiles[id]
                let shop = p?.business_name?.trimmingCharacters(in: .whitespaces) ?? ""
                let person = p?.user_name?.trimmingCharacters(in: .whitespaces) ?? ""
                let email = emails[id] ?? ""
                let name = !shop.isEmpty ? shop : (!person.isEmpty ? person : (email.isEmpty ? "Unknown user" : email))
                let detail = [shop.isEmpty ? nil : person.isEmpty ? nil : person, email.isEmpty ? nil : email]
                    .compactMap { $0 }.joined(separator: " · ")
                names[id] = (name, detail)
            }
        }
        func people(_ seen: [UUID: Date]) -> [Person] {
            seen.map { Person(id: $0.key, name: names[$0.key]?.name ?? "Unknown user", detail: names[$0.key]?.detail ?? "", lastSeen: $0.value) }
                // Most recently active first; nothing pinned.
                .sorted { $0.lastSeen > $1.lastSeen }
        }
        web = people(webOnline)
        app = people(appOnline.mapValues { $0.lastSeenAt })
        loaded = true
    }
}
