//
//  StarredUsers.swift
//  Bakeri Admin
//
//  Users the admin has starred to keep an eye on, and Bakeri's own team
//  accounts (Harvey 2026-11-02). Team accounts sit at the very top of the
//  Users list (collapsible), then starred ones. Saved on this Mac only
//  (UserDefaults) — the admin app has one user.
//

import SwiftUI

@MainActor
final class StarredUsers: ObservableObject {
    static let shared = StarredUsers()

    private let key = "starredUserIDs"
    private let teamKey = "teamUserIDs"
    private let collapsedKey = "teamCollapsed"
    @Published private(set) var ids: Set<UUID>
    @Published private(set) var teamIDs: Set<UUID>
    /// Team rows hidden in the Users list.
    @Published var teamCollapsed: Bool {
        didSet { UserDefaults.standard.set(teamCollapsed, forKey: collapsedKey) }
    }

    private init() {
        func load(_ k: String) -> Set<UUID> {
            Set((UserDefaults.standard.stringArray(forKey: k) ?? []).compactMap(UUID.init(uuidString:)))
        }
        ids = load("starredUserIDs")
        teamIDs = load("teamUserIDs")
        teamCollapsed = UserDefaults.standard.bool(forKey: "teamCollapsed")
    }

    func contains(_ id: UUID) -> Bool { ids.contains(id) }
    func isTeam(_ id: UUID) -> Bool { teamIDs.contains(id) }

    func toggle(_ id: UUID) {
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
        UserDefaults.standard.set(ids.map(\.uuidString), forKey: key)
    }

    func toggleTeam(_ id: UUID) {
        if teamIDs.contains(id) { teamIDs.remove(id) } else { teamIDs.insert(id) }
        UserDefaults.standard.set(teamIDs.map(\.uuidString), forKey: teamKey)
    }
}

struct StarButton: View {
    let userID: UUID
    @ObservedObject private var starred = StarredUsers.shared

    var body: some View {
        let on = starred.contains(userID)
        Button { starred.toggle(userID) } label: {
            Image(systemName: on ? "star.fill" : "star")
                .font(.system(size: 13))
                .foregroundStyle(on ? DS.gold : DS.textTertiary)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(on ? "Unstar" : "Star to keep at the top")
    }
}
