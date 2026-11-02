//
//  StarredUsers.swift
//  Bakeri Admin
//
//  Users the admin has starred to keep an eye on (Harvey 2026-11-02): they
//  sit at the top of the Users list and are marked in Online Now. Saved on
//  this Mac only (UserDefaults) — the admin app has one user.
//

import SwiftUI

@MainActor
final class StarredUsers: ObservableObject {
    static let shared = StarredUsers()

    private let key = "starredUserIDs"
    @Published private(set) var ids: Set<UUID>

    private init() {
        let raw = UserDefaults.standard.stringArray(forKey: key) ?? []
        ids = Set(raw.compactMap(UUID.init(uuidString:)))
    }

    func contains(_ id: UUID) -> Bool { ids.contains(id) }

    func toggle(_ id: UUID) {
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
        UserDefaults.standard.set(ids.map(\.uuidString), forKey: key)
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
