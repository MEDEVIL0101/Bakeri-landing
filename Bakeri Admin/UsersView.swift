//
//  UsersView.swift
//  Bakeri Admin
//
//  Module 3 — All Users list with search, filter by role/status, and sorting.
//

import SwiftUI

struct UsersView: View {
    @Binding var selectedUser: AdminUser?
    /// Clicking a slug: show that storefront in the detail pane.
    var onOpenStorefront: ((AdminUser) -> Void)? = nil

    @State private var users: [AdminUser] = []
    @State private var searchText = ""
    @State private var roleFilter: RoleFilter = .all
    @State private var planFilter: PlanFilter = .all
    @State private var sortOrder: [KeyPathComparator<AdminUser>] = [
        KeyPathComparator(\.lastActiveSortDate, order: .reverse)
    ]
    @State private var isLoading = false
    @State private var loadError: String?
    @ObservedObject private var starred = StarredUsers.shared
    @State private var starredOnly = false

    private var filtered: [AdminUser] {
        // Growth Partners aren't app users: they live on the Growth Partners screen.
        var r = users.filter { !$0.isPartner }
        // Abandoned sign-ups aren't users: only their own filter shows them.
        switch roleFilter {
        case .bakers: r = r.filter { $0.isBaker && !$0.abandonedSignup }
        case .buyers:  r = r.filter { !$0.isBaker && !$0.abandonedSignup && !$0.isPartner && !$0.isForumOnly }
        case .abandoned: r = r.filter { $0.abandonedSignup }
        case .forum:   r = r.filter { $0.isForumOnly }
        case .all:     r = r.filter { !$0.abandonedSignup && !$0.isForumOnly }
        }
        switch planFilter {
        case .all:         break
        case .pro:         r = r.filter { $0.planBadgeKind == .pro }
        case .starter:     r = r.filter { $0.planBadgeKind == .starter }
        case .freeStarter: r = r.filter { $0.planBadgeKind == .freeStarter }
        case .trialing:    r = r.filter { $0.plan?.status == "trialing" }
        case .none:        r = r.filter { $0.planBadgeKind == .none }
        }
        if starredOnly { r = r.filter { starred.contains($0.id) } }
        if !searchText.isEmpty {
            r = r.filter {
                $0.displayName.localizedCaseInsensitiveContains(searchText) ||
                $0.email.localizedCaseInsensitiveContains(searchText) ||
                ($0.bakeryName ?? "").localizedCaseInsensitiveContains(searchText)
            }
        }
        r.sort(using: sortOrder)
        // Always exactly the sort order: nothing is pinned (Harvey 2026-11-15).
        // Collapsed team accounts are hidden (a search still finds them).
        if starred.teamCollapsed && searchText.isEmpty { r = r.filter { !starred.isTeam($0.id) } }
        return r
    }

    private var selectionBinding: Binding<UUID?> {
        Binding(
            get: { selectedUser?.id },
            set: { newID in selectedUser = filtered.first { $0.id == newID } }
        )
    }

    var body: some View {
        ZStack {
            DS.pageBg.ignoresSafeArea()
            VStack(spacing: 0) {
                toolbarArea
                Divider()
                if isLoading {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if filtered.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "person.slash").font(.system(size: 36)).foregroundStyle(.tertiary)
                        Text("No users found").font(.title3).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    usersTable
                }
            }
        }
        .task { await loadUsers() }

        .task {
            // Refresh only presence data every 30 seconds — keeps Online badge live
            // without the expense of re-fetching all auth users
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard !Task.isCancelled, !users.isEmpty else { continue }
                let presenceMap = (try? await SupabaseAdminService.shared.fetchPresence()) ?? [:]
                let webMap = (try? await SupabaseAdminService.shared.fetchWebPresence()) ?? [:]
                users = users.map { user in
                    var u = user
                    u.lastSeenAt    = presenceMap[user.id]?.lastSeenAt
                    u.appVersion    = presenceMap[user.id]?.appVersion
                    u.webLastSeenAt = webMap[user.id]
                    return u
                }
            }
        }
    }

    // MARK: - Toolbar

    private var toolbarArea: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("All Users").font(.system(size: 18, weight: .bold)).foregroundStyle(DS.textPrimary)
                    Text("\(filtered.count) shown · \(users.filter { !$0.abandonedSignup && !$0.isPartner && !$0.isForumOnly }.count) users · \(users.filter { $0.isBaker && !$0.abandonedSignup }.count) bakers · \(users.filter(\.abandonedSignup).count) abandoned sign-ups · \(users.filter(\.isForumOnly).count) forum members")
                        .font(.system(size: 11)).foregroundStyle(DS.textSecondary)
                    Text(planSummary)
                        .font(.system(size: 11)).foregroundStyle(DS.textTertiary)
                    if let loadError {
                        Text(loadError).font(.system(size: 11, weight: .medium)).foregroundStyle(DS.danger)
                    }
                }
                Spacer()
                if isLoading { ProgressView().scaleEffect(0.7) }
                Button { Task { await loadUsers() } } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 13, weight: .medium))
                        .foregroundStyle(DS.textSecondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 12)

            HStack(spacing: 10) {
                // Search
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(DS.textTertiary)
                    TextField("Search users…", text: $searchText).font(.system(size: 13)).textFieldStyle(.plain)
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(DS.cardBg)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DS.cardBorder))
                .frame(maxWidth: 200)

                // Role filter
                Picker("Role", selection: $roleFilter) {
                    Text("All").tag(RoleFilter.all)
                    Text("Bakers").tag(RoleFilter.bakers)
                    Text("Abandoned sign-ups").tag(RoleFilter.abandoned)
                    Text("Buyers").tag(RoleFilter.buyers)
                    Text("Forum").tag(RoleFilter.forum)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 430)

                Picker("Plan", selection: $planFilter) {
                    Text("All plans").tag(PlanFilter.all)
                    Text("Pro").tag(PlanFilter.pro)
                    Text("Starter (paid)").tag(PlanFilter.starter)
                    Text("Free Starter").tag(PlanFilter.freeStarter)
                    Text("On trial").tag(PlanFilter.trialing)
                    Text("No plan").tag(PlanFilter.none)
                }
                .labelsHidden()
                .frame(width: 140)

                // Team accounts: show or hide them.
                Button {
                    starred.teamCollapsed.toggle()
                } label: {
                    Label("Team (\(starred.teamIDs.count))", systemImage: starred.teamCollapsed ? "chevron.right" : "chevron.down")
                }
                .help(starred.teamCollapsed ? "Show team accounts" : "Hide team accounts")
                .disabled(starred.teamIDs.isEmpty)

                Toggle(isOn: $starredOnly) {
                    Label("Starred (\(starred.ids.count))", systemImage: starredOnly ? "star.fill" : "star")
                }
                .toggleStyle(.button)
            }
            .padding(.horizontal, 20).padding(.bottom, 12)
        }
        .background(DS.cardBg)
    }

    private var planSummary: String {
        let users = self.users.filter { !$0.abandonedSignup && !$0.isPartner && !$0.isForumOnly }
        let pro = users.filter { $0.planBadgeKind == .pro }.count
        let starter = users.filter { $0.planBadgeKind == .starter }.count
        let free = users.filter { $0.planBadgeKind == .freeStarter }.count
        let trial = users.filter { $0.plan?.status == "trialing" }.count
        let none = users.filter { $0.planBadgeKind == .none }.count
        return "\(pro) Pro · \(starter) Starter · \(free) Free Starter · \(trial) on trial · \(none) no plan"
    }

    // MARK: - Column header

    // MARK: - User table (native macOS Table — draggable column dividers + sortable headers)

    private var usersTable: some View {
        // The columns need ~1,000pt; narrower panes scroll sideways.
        Table(filtered, selection: selectionBinding, sortOrder: $sortOrder) {
            TableColumn("★") { user in
                StarButton(userID: user.id)
            }
            .width(28)

            TableColumn("Email / Bakery / Name", sortUsing: KeyPathComparator(\.email)) { user in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(user.email)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(DS.textPrimary)
                            .lineLimit(1)
                        if starred.isTeam(user.id) {
                            Text("Team")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(DS.textPrimary, in: Capsule())
                        }
                    }
                    HStack(spacing: 4) {
                        if let bakery = user.bakeryName, !bakery.isEmpty {
                            Text(bakery)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(DS.brand)
                                .lineLimit(1)
                            Text("·")
                                .font(.system(size: 10))
                                .foregroundStyle(DS.textTertiary)
                        }
                        Text(user.displayName)
                            .font(.system(size: 11))
                            .foregroundStyle(DS.textSecondary)
                            .lineLimit(1)
                    }
                }
                .padding(.vertical, 4)
            }
            .width(min: 220, ideal: 300)

            TableColumn("Role", sortUsing: KeyPathComparator(\.roleSortKey)) { user in
                RoleBadge(isBaker: user.isBaker, abandonedSignup: user.abandonedSignup, isPartner: user.isPartner, isForumMember: user.isForumOnly).fixedSize()
            }
            .width(min: 70, ideal: 110, max: 140)

            TableColumn("Plan", sortUsing: KeyPathComparator(\.planSortRank)) { user in
                HStack(spacing: 6) {
                    PlanBadge(kind: user.planBadgeKind).fixedSize()
                    if let note = user.planNote {
                        Text(note)
                            .font(.system(size: 10.5))
                            .foregroundStyle(user.plan?.status == "past_due" ? DS.danger : DS.textTertiary)
                            .lineLimit(1)
                    }
                }
            }
            .width(min: 90, ideal: 170, max: 240)

            TableColumn("Stripe", sortUsing: KeyPathComparator(\.stripeSortRank)) { user in
                if user.isBaker {
                    StripeStatusBadge(connected: user.stripeConnected, started: user.stripeStarted).fixedSize()
                } else {
                    Text("—").font(.system(size: 11)).foregroundStyle(DS.textTertiary)
                }
            }
            .width(min: 90, ideal: 120, max: 150)

            TableColumn("Web Slug", sortUsing: KeyPathComparator(\.webSlugSortKey)) { user in
                if let slug = user.webSlug {
                    if user.storefrontURL != nil {
                        // Opens the storefront in a pane here (not the browser).
                        Button { onOpenStorefront?(user) } label: {
                            Text(slug)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(DS.brand)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .buttonStyle(.plain)
                        .help("View storefront")
                    } else {
                        Text(slug).font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(DS.textSecondary).lineLimit(1)
                    }
                } else {
                    Text("—").font(.system(size: 11)).foregroundStyle(DS.textTertiary)
                }
            }
            .width(min: 110, ideal: 170, max: 260)

            TableColumn("Joined", sortUsing: KeyPathComparator(\.joinedSortDate)) { user in
                Text(user.signedUpAt.map(fmtDate) ?? (user.isForumOnly ? "Forum \(fmtDate(user.createdAt))" : "Abandoned \(fmtDate(user.createdAt))"))
                    .font(.system(size: 11))
                    .foregroundStyle(DS.textSecondary)
                    .lineLimit(1)
            }
            .width(min: 80, ideal: 96, max: 130)

            TableColumn("Last Active", sortUsing: KeyPathComparator(\.lastActiveSortDate)) { user in
                Text(relTime(user.lastActiveAt))
                    .font(.system(size: 11))
                    .foregroundStyle(DS.textTertiary)
                    .lineLimit(1)
            }
            .width(min: 80, ideal: 100, max: 140)

            TableColumn("Status", sortUsing: KeyPathComparator(\.statusSortRank)) { user in
                HStack(spacing: 5) {
                    UserStatusBadge(status: user.accountStatus).fixedSize()
                    // Which app they're in right now.
                    if let place = user.onlineWhere {
                        Text(place).font(.system(size: 10.5)).foregroundStyle(DS.textTertiary).lineLimit(1)
                    }
                }
            }
            .width(min: 80, ideal: 100, max: 140)

            TableColumn("App Version", sortUsing: KeyPathComparator(\.appVersionSortKey)) { user in
                if let v = user.appVersion {
                    Text(v).font(.system(size: 11, design: .monospaced)).foregroundStyle(DS.textSecondary)
                } else {
                    Text("—").font(.system(size: 11)).foregroundStyle(DS.textTertiary)
                }
            }
            .width(min: 80, ideal: 96, max: 120)
        }
        .contextMenu(forSelectionType: UUID.self) { ids in
            if let id = ids.first {
                Button(starred.isTeam(id) ? "Remove from team accounts" : "Mark as team account") { starred.toggleTeam(id) }
                Button(starred.contains(id) ? "Unstar" : "Star") { starred.toggle(id) }
            }
        }
        .scrollsHorizontally(minWidth: 1000)
    }

    // MARK: - Helpers

    private func fmtDate(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "MMM d, yyyy"; return f.string(from: d)
    }

    private func relTime(_ d: Date?) -> String {
        guard let d else { return "Never" }
        let diff = Date().timeIntervalSince(d)
        if diff < 3600    { return "\(Int(diff/60))m ago" }
        if diff < 86400   { return "\(Int(diff/3600))h ago" }
        return "\(Int(diff/86400))d ago"
    }

    // MARK: - Data

    private func loadUsers() async {
        isLoading = true
        defer { isLoading = false }
        // All three fetches run concurrently
        async let authFetch     = SupabaseAdminService.shared.fetchAuthUsers()
        async let profileFetch  = SupabaseAdminService.shared.fetchProfiles()
        async let presenceFetch = SupabaseAdminService.shared.fetchPresence()
        async let planFetch     = SupabaseAdminService.shared.fetchVendorPlans()
        async let webFetch      = SupabaseAdminService.shared.fetchWebPresence()
        async let partnerFetch  = SupabaseAdminService.shared.fetchGrowthPartnerIds()
        let authUsers   = (try? await authFetch)    ?? []
        let profiles    = (try? await profileFetch) ?? []
        let presenceMap = (try? await presenceFetch) ?? [:]
        // Plans decide who completed sign-up: without them, show an error
        // rather than label everyone an abandoned sign-up.
        guard let planMap = try? await planFetch else {
            loadError = "Couldn’t load plans, so sign-up status is unknown. Refresh to try again."
            return
        }
        loadError = nil
        let webMap      = (try? await webFetch) ?? [:]
        let partnerIds  = (try? await partnerFetch) ?? []
        if authUsers.isEmpty { users = []; return }   // real accounts only — never sample data
        let profileMap = Dictionary(uniqueKeysWithValues: profiles.map { ($0.id, $0) })
        users = authUsers.map { auth in
            var user = AdminUser(
                id: auth.id,
                email: auth.email ?? "—",
                profile: profileMap[auth.id],
                createdAt: parseAuthDate(auth.created_at) ?? .distantPast,
                lastSignInAt: auth.last_sign_in_at.flatMap { parseAuthDate($0) },
                isBanned: auth.banned_until != nil
            )
            user.lastSeenAt = presenceMap[auth.id]?.lastSeenAt
            user.appVersion = presenceMap[auth.id]?.appVersion
            user.plan       = planMap[auth.id]
            user.webLastSeenAt = webMap[auth.id]
            user.isPartner     = partnerIds.contains(auth.id)
            user.isForumMember = auth.user_metadata?.signup_source == "community"
            return user
        }
    }

    // Supabase Auth dates use microseconds (6 decimal places, e.g. 2026-06-12T10:30:00.123456Z).
    // Try fractional first, then bare, then strip sub-milliseconds as a fallback.
    private func parseAuthDate(_ s: String) -> Date? {
        let withFrac = ISO8601DateFormatter()
        withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFrac.date(from: s) { return d }

        let noFrac = ISO8601DateFormatter()
        noFrac.formatOptions = [.withInternetDateTime]
        if let d = noFrac.date(from: s) { return d }

        // Trim to 3 decimal places and retry (handles microseconds on older OS versions)
        if let dotRange = s.range(of: "."), let zRange = s.range(of: "Z", options: .backwards) {
            let frac = String(s[dotRange.upperBound..<zRange.lowerBound])
            if frac.count > 3 {
                let trimmed = String(s[..<dotRange.upperBound]) + String(frac.prefix(3)) + "Z"
                return withFrac.date(from: trimmed)
            }
        }
        return nil
    }

    enum RoleFilter { case all, bakers, abandoned, buyers, forum }
    enum PlanFilter { case all, pro, starter, freeStarter, trialing, none }
}
