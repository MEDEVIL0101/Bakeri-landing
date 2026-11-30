//
//  SupabaseAdminService.swift
//  Bakeri Admin
//
//  All Supabase REST + Auth Admin API calls using the service_role key.
//  Uses raw URLSession + PostgREST — no SDKs required.
//

import Foundation

@MainActor
final class SupabaseAdminService: ObservableObject {

    static let shared = SupabaseAdminService()
    private init() {}

    private let baseURL = SupabaseConfig.projectURL
    private let authKey = SupabaseConfig.serviceRoleKey

    // MARK: - Request builders

    private func request(path: String, method: String = "GET",
                         query: [String: String] = [:], body: Data? = nil) -> URLRequest {
        var components = URLComponents(string: baseURL + path)!
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var req = URLRequest(url: components.url!)
        req.httpMethod = method
        req.setValue("Bearer \(authKey)", forHTTPHeaderField: "Authorization")
        req.setValue(authKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("return=representation", forHTTPHeaderField: "Prefer")
        req.httpBody = body
        return req
    }

    private func authRequest(path: String, method: String = "GET", body: Data? = nil) -> URLRequest {
        var req = URLRequest(url: URL(string: baseURL + path)!)
        req.httpMethod = method
        req.setValue("Bearer \(authKey)", forHTTPHeaderField: "Authorization")
        req.setValue(authKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        return req
    }

    // MARK: - Website analytics

    /// bakeriapp.com traffic for [from, to] (calendar days, Toronto time) — admin_site_stats().
    func fetchSiteStats(from: Date, to: Date) async throws -> SiteStats {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/Toronto")
        let body = try JSONSerialization.data(withJSONObject: [
            "p_from": f.string(from: from), "p_to": f.string(from: to), "p_tz": "America/Toronto",
        ])
        let req = request(path: "/rest/v1/rpc/admin_site_stats", method: "POST", body: body)
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw NSError(domain: "SiteStats", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"])
        }
        return try JSONDecoder().decode(SiteStats.self, from: data)
    }

    // MARK: - Profiles

    func fetchProfiles() async throws -> [BakeriProfile] {
        let req = request(path: "/rest/v1/profiles", query: [
            "order": "updated_at.desc",
            "select": "id,user_name,email,business_name,bio,location,specialty_tags,community_handle,follower_count,following_count,baker_type,marketplace_onboarded,updated_at,profile_slug,stripe_connect_account_id,stripe_connect_onboarding_complete"
        ])
        let (data, _) = try await URLSession.shared.data(for: req)
        return try JSONDecoder().decode([BakeriProfile].self, from: data)
    }

    func fetchProfilesForUsers(_ userIds: [UUID]) async throws -> [UUID: BakeriProfile] {
        guard !userIds.isEmpty else { return [:] }
        let idList = userIds.map { $0.uuidString }.joined(separator: ",")
        let req = request(path: "/rest/v1/profiles", query: [
            "id": "in.(\(idList))",
            "select": "id,user_name,email,business_name,location,baker_type"
        ])
        let (data, _) = try await URLSession.shared.data(for: req)
        let profiles = (try? JSONDecoder().decode([BakeriProfile].self, from: data)) ?? []
        return Dictionary(uniqueKeysWithValues: profiles.map { ($0.id, $0) })
    }

    // MARK: - Vendor applications (city/state given on the public application form)

    // Keyed by lower-cased email — the only link back to a real account,
    // since applications are submitted before signup and carry no user_id.
    func fetchVendorApplicationLocations() async throws -> [String: VendorApplicationLocation] {
        let req = request(path: "/rest/v1/vendor_applications", query: [
            "select": "email,city,state_province"
        ])
        let (data, _) = try await URLSession.shared.data(for: req)
        let rows = (try? JSONDecoder().decode([VendorApplicationLocation].self, from: data)) ?? []
        var result: [String: VendorApplicationLocation] = [:]
        for row in rows {
            result[row.email.lowercased()] = row
        }
        return result
    }

    // MARK: - Registration events (IP + Cloudflare country at signup)

    func fetchRegistrationEvents() async throws -> [UUID: RegistrationEventInfo] {
        let req = request(path: "/rest/v1/registration_events", query: [
            "select": "user_id,ip_address,country_code"
        ])
        let (data, _) = try await URLSession.shared.data(for: req)
        let rows = (try? JSONDecoder().decode([RegistrationEventInfo].self, from: data)) ?? []
        return Dictionary(uniqueKeysWithValues: rows.map { ($0.user_id, $0) })
    }

    // MARK: - Auth users (admin endpoint)

    func fetchAuthUsers(page: Int = 1, perPage: Int = 200) async throws -> [AuthUserRecord] {
        let req = authRequest(path: "/auth/v1/admin/users?page=\(page)&per_page=\(perPage)")
        let (data, _) = try await URLSession.shared.data(for: req)
        // Supabase wraps in { users: [...] }
        struct Wrapper: Codable { let users: [AuthUserRecord] }
        if let wrapped = try? JSONDecoder().decode(Wrapper.self, from: data) { return wrapped.users }
        return (try? JSONDecoder().decode([AuthUserRecord].self, from: data)) ?? []
    }

    func banUser(id: UUID, banDuration: String = "876000h") async throws {
        let payload = ["ban_duration": banDuration]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let req = authRequest(path: "/auth/v1/admin/users/\(id.uuidString)", method: "PUT", body: body)
        let (_, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode)
        else { throw AdminError.updateFailed }
    }

    func unbanUser(id: UUID) async throws {
        let payload = ["ban_duration": "none"]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let req = authRequest(path: "/auth/v1/admin/users/\(id.uuidString)", method: "PUT", body: body)
        let (_, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode)
        else { throw AdminError.updateFailed }
    }

    func deleteUser(id: UUID) async throws {
        let req = authRequest(path: "/auth/v1/admin/users/\(id.uuidString)", method: "DELETE")
        let (_, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode)
        else { throw AdminError.updateFailed }
    }

    // MARK: - Marketplace listings (menu_items with marketplace columns)

    func fetchListings(kind: String? = nil) async throws -> [MarketplaceListing] {
        var query: [String: String] = [
            "is_listed_in_marketplace": "eq.true",
            "order": "updated_at.desc",
            "select": "id,user_id,name,item_description,category,default_price,is_active,listing_kind,available_qty_today,marketplace_price_from,lead_days,is_listed_in_marketplace,created_at,updated_at"
        ]
        if let k = kind { query["listing_kind"] = "eq.\(k)" }
        let req = request(path: "/rest/v1/menu_items", query: query)
        let (data, _) = try await URLSession.shared.data(for: req)
        var listings = (try? JSONDecoder().decode([MarketplaceListing].self, from: data)) ?? []

        // Join baker profiles (no FK in DB, so manual join)
        let userIds = Array(Set(listings.map { $0.user_id }))
        if let profileMap = try? await fetchProfilesForUsers(userIds) {
            listings = listings.map { listing in
                var l = listing
                if let p = profileMap[listing.user_id] {
                    l.profiles = MarketplaceListing.ProfileEmbed(
                        user_name: p.user_name,
                        business_name: p.business_name,
                        location: p.location
                    )
                }
                return l
            }
        }
        return listings
    }

    // Sum price_per_unit * quantity for paid marketplace orders (5% = Bakeri revenue)
    func fetchMarketplaceGTV() async throws -> Double {
        // Step 1: get all paid marketplace order IDs
        let ordersReq = request(path: "/rest/v1/orders", query: [
            "order_source": "eq.marketplace",
            "is_paid":      "eq.true",
            "select":       "id,user_id"
        ])
        let (ordersData, _) = try await URLSession.shared.data(for: ordersReq)
        struct IdOnly: Codable { let id: UUID; let user_id: UUID? }
        let team = (try? await fetchTeamAccountIDs()) ?? []
        let orderIds = (try? JSONDecoder().decode([IdOnly].self, from: ordersData))?
            .filter { $0.user_id.map { !team.contains($0) } ?? true }.map { $0.id } ?? []
        guard !orderIds.isEmpty else { return 0 }

        // Step 2: sum line items for those orders
        let idList = orderIds.map { $0.uuidString }.joined(separator: ",")
        let itemsReq = request(path: "/rest/v1/order_items", query: [
            "order_id":   "in.(\(idList))",
            "deleted_at": "is.null",
            "select":     "price_per_unit,quantity"
        ])
        let (itemsData, _) = try await URLSession.shared.data(for: itemsReq)
        struct Item: Codable { let price_per_unit: Double?; let quantity: Int? }
        let items = (try? JSONDecoder().decode([Item].self, from: itemsData)) ?? []
        return items.reduce(0) { $0 + ($1.price_per_unit ?? 0) * Double($1.quantity ?? 1) }
    }

    // MARK: - Daily analytics (real data)

    func fetchDailyMetrics(days: Int = 30) async throws -> [DailyMetric] {
        let calendar = Calendar.current
        let now      = Date()
        let dayFmt   = DateFormatter(); dayFmt.dateFormat = "yyyy-MM-dd"

        struct Bucket { var gtv = 0.0; var orders = 0; var newUsers = 0; var newBakers = 0 }
        var buckets: [String: Bucket] = Dictionary(
            uniqueKeysWithValues: (0..<days).map { i in
                let d = calendar.date(byAdding: .day, value: -(days - 1 - i), to: now)!
                return (dayFmt.string(from: d), Bucket())
            }
        )

        // RPC computes the JOIN server-side — avoids all client-side query size limits.
        // Daily buckets are local days, same as the Admin's date ranges.
        let rpcBody = try? JSONSerialization.data(withJSONObject: ["p_days": days, "p_tz": TimeZone.current.identifier])
        let rpcReq  = request(path: "/rest/v1/rpc/admin_daily_order_metrics", method: "POST", body: rpcBody)

        struct RPCRow: Codable {
            let day: String          // Postgres DATE → "2026-06-15"
            let order_count: Int
            let daily_gtv: Double
        }

        // New users = completed sign-ups, on the day they signed up (the same
        // rows the "New users" drill-down lists). Email-only accounts aren't users.
        async let rpcFetch    = URLSession.shared.data(for: rpcReq)
        async let usersFetch  = fetchDrill(metric: "users", from: nil, to: nil, key: nil)
        async let bakersFetch = fetchDrill(metric: "users", from: nil, to: nil, key: "bakers")

        let (rpcData, _) = try await rpcFetch
        let users        = (try? await usersFetch) ?? []
        let bakerIds     = Set(((try? await bakersFetch) ?? []).map(\.id))
        let rpcRows      = (try? JSONDecoder().decode([RPCRow].self, from: rpcData)) ?? []

        for row in rpcRows {
            guard buckets[row.day] != nil else { continue }
            buckets[row.day]!.orders = row.order_count
            buckets[row.day]!.gtv   = row.daily_gtv
        }

        for user in users {
            guard let date = user.date else { continue }
            let key = dayFmt.string(from: date)
            guard buckets[key] != nil else { continue }
            buckets[key]!.newUsers += 1
            if bakerIds.contains(user.id) { buckets[key]!.newBakers += 1 }
        }

        return (0..<days).map { i in
            let date = calendar.date(byAdding: .day, value: -(days - 1 - i), to: now)!
            let key  = dayFmt.string(from: date)
            let b    = buckets[key] ?? Bucket()
            return DailyMetric(date: date, gtv: b.gtv, revenue: b.gtv * 0.05,
                               orders: b.orders, newUsers: b.newUsers, newBakers: b.newBakers)
        }
    }

    // MARK: - Actual platform revenue (Stripe)

    /// Bakerï's real revenue for [from, to) — application fees + subscriptions, from Stripe.
    func fetchPlatformRevenue(from: Date? = nil, to: Date? = nil) async throws -> PlatformRevenue {
        let iso = ISO8601DateFormatter()
        let params: [String: Any] = [
            "from": from.map { iso.string(from: $0) } ?? NSNull(),
            "to":   to.map   { iso.string(from: $0) } ?? NSNull(),
            "tz":   TimeZone.current.identifier
        ]
        let body = try JSONSerialization.data(withJSONObject: params)
        let req  = authRequest(path: "/functions/v1/admin-platform-revenue", method: "POST", body: body)
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw NSError(domain: "PlatformRevenue", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"])
        }
        return try JSONDecoder().decode(PlatformRevenue.self, from: data)
    }

    // MARK: - Pre-order batches

    func fetchPreOrderBatches() async throws -> [PreOrderBatch] {
        let req = request(path: "/rest/v1/preorder_batches_with_stats", query: [
            "order":  "order_cutoff.asc",
            "select": "id,baker_user_id,title,category,pickup_date,order_cutoff,total_slots,price_per_slot,filled_slots"
        ])
        let (data, _) = try await URLSession.shared.data(for: req)
        struct RawBatch: Codable {
            let id: UUID; let baker_user_id: UUID; let title: String
            let category: String?; let pickup_date: String; let order_cutoff: String
            let total_slots: Int; let price_per_slot: Double; let filled_slots: Int
        }
        let batches = (try? JSONDecoder().decode([RawBatch].self, from: data)) ?? []
        guard !batches.isEmpty else { return [] }

        let userIds    = Array(Set(batches.map { $0.baker_user_id }))
        let profileMap = (try? await fetchProfilesForUsers(userIds)) ?? [:]
        let df         = DateFormatter(); df.dateFormat = "yyyy-MM-dd"; df.timeZone = TimeZone(identifier: "UTC")

        return batches.compactMap { b in
            guard let pickup = df.date(from: b.pickup_date),
                  let cutoff = df.date(from: b.order_cutoff) else { return nil }
            let profile = profileMap[b.baker_user_id]
            return PreOrderBatch(
                id:            b.id,
                listingId:     b.id,
                name:          b.title,
                bakerName:     profile?.user_name     ?? "Unknown",
                bakeryName:    profile?.business_name ?? "Unknown Bakery",
                totalBatchQty: b.total_slots,
                orderedQty:    b.filled_slots,
                deliveryDate:  pickup,
                cutoffDate:    cutoff,
                priceFrom:     b.price_per_slot,
                category:      b.category ?? "Bakery"
            )
        }
    }

    // MARK: - Per-baker platform GTV (potential revenue if all orders used payment flow)

    /// Orders created in [from, to); nil bounds are unbounded (both nil = all time).
    func fetchPlatformSummary(from: Date? = nil, to: Date? = nil) async throws -> [BakerOrderSummary] {
        // RPC does the JOIN in Postgres — avoids all client-side URL and decode size limits
        let iso = ISO8601DateFormatter()
        let params: [String: Any] = [
            "p_from": from.map { iso.string(from: $0) } ?? NSNull(),
            "p_to":   to.map   { iso.string(from: $0) } ?? NSNull()
        ]
        let rpcBody = try? JSONSerialization.data(withJSONObject: params)
        let rpcReq  = request(path: "/rest/v1/rpc/admin_platform_summary_range", method: "POST", body: rpcBody)
        let (data, _) = try await URLSession.shared.data(for: rpcReq)

        struct RPCRow: Codable {
            let baker_user_id: UUID
            let order_count: Int
            let total_gtv: Double
            let paid_gtv: Double
        }

        let rows = (try? JSONDecoder().decode([RPCRow].self, from: data)) ?? []
        guard !rows.isEmpty else { return [] }

        let profileMap = (try? await fetchProfilesForUsers(rows.map { $0.baker_user_id })) ?? [:]
        return rows.map { row in
            let p = profileMap[row.baker_user_id]
            return BakerOrderSummary(
                id:         row.baker_user_id,
                name:       p?.business_name ?? p?.user_name ?? "Unknown",
                orderCount: row.order_count,
                totalGTV:   row.total_gtv,
                paidGTV:    row.paid_gtv
            )
        }
        .filter { $0.orderCount > 0 }
        .sorted { $0.totalGTV > $1.totalGTV }
    }

    func updateListingStatus(id: UUID, isActive: Bool) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["is_active": isActive])
        let req = request(path: "/rest/v1/menu_items", method: "PATCH",
                          query: ["id": "eq.\(id.uuidString)"], body: body)
        let (_, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode)
        else { throw AdminError.updateFailed }
    }

    // MARK: - Marketplace orders

    func fetchMarketplaceOrders(status: String? = nil) async throws -> [MarketplaceOrder] {
        var query: [String: String] = [
            "order_source": "eq.marketplace",
            "order": "created_at.desc",
            "select": "id,user_id,order_name,customer_name,customer_email,due_date,status,is_paid,order_source,marketplace_status,buyer_profile_id,buyer_display_name,created_at"
        ]
        if let s = status { query["marketplace_status"] = "eq.\(s)" }
        let req = request(path: "/rest/v1/orders", query: query)
        let (data, _) = try await URLSession.shared.data(for: req)
        return (try? JSONDecoder().decode([MarketplaceOrder].self, from: data)) ?? []
    }

    // MARK: - Feedback / support tickets

    func fetchFeedback(status: String? = nil) async throws -> [FeedbackTicket] {
        var query: [String: String] = [
            "order": "created_at.desc",
            "select": "id,user_id,category,message,app_version,os_version,created_at,admin_status,assigned_to"
        ]
        if let s = status { query["admin_status"] = "eq.\(s)" }
        let req = request(path: "/rest/v1/feedback", query: query)
        let (data, _) = try await URLSession.shared.data(for: req)
        return (try? JSONDecoder().decode([FeedbackTicket].self, from: data)) ?? []
    }

    func updateTicketStatus(id: UUID, status: String, assignedTo: String? = nil) async throws {
        var payload: [String: Any] = ["admin_status": status]
        if let a = assignedTo { payload["assigned_to"] = a }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let req = request(path: "/rest/v1/feedback", method: "PATCH",
                          query: ["id": "eq.\(id.uuidString)"], body: body)
        let (_, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode)
        else { throw AdminError.updateFailed }
    }

    // MARK: - CRM pipeline

    private func checked(_ req: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw NSError(domain: "Admin", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"])
        }
        return data
    }

    /// Every vendor's joined-up signals + the 26-week platform series (admin_intelligence RPC).
    func fetchIntelligence() async throws -> IntelSnapshot {
        let req = request(path: "/rest/v1/rpc/admin_intelligence", method: "POST", body: Data("{}".utf8))
        return try JSONDecoder().decode(IntelSnapshot.self, from: try await checked(req))
    }

    // MARK: - Team accounts (left out of every admin analytics function)

    func fetchTeamAccountIDs() async throws -> Set<UUID> {
        struct Row: Decodable { let user_id: UUID }
        let req = request(path: "/rest/v1/admin_team_accounts", query: ["select": "user_id"])
        return Set(try JSONDecoder().decode([Row].self, from: try await checked(req)).map(\.user_id))
    }

    func setTeamAccount(_ id: UUID, isTeam: Bool) async throws {
        let req = isTeam
            ? request(path: "/rest/v1/admin_team_accounts", method: "POST", query: ["on_conflict": "user_id"],
                      body: try JSONSerialization.data(withJSONObject: ["user_id": id.uuidString]))
            : request(path: "/rest/v1/admin_team_accounts", method: "DELETE", query: ["user_id": "eq.\(id.uuidString)"])
        var r = req
        if isTeam { r.setValue("resolution=ignore-duplicates,return=minimal", forHTTPHeaderField: "Prefer") }
        _ = try await checked(r)
    }

    // MARK: - Acquisition + Customer Picture

    func fetchCustomerProfiles() async throws -> [CustomerProfile] {
        let req = request(path: "/rest/v1/rpc/admin_customer_profiles", method: "POST", body: Data("{}".utf8))
        return try JSONDecoder().decode([CustomerProfile].self, from: try await checked(req))
    }

    func fetchAcquisitionWeekly(weeks: Int = 12) async throws -> [AcqWeek] {
        let body = try JSONSerialization.data(withJSONObject: ["p_weeks": weeks])
        let req = request(path: "/rest/v1/rpc/admin_acquisition_weekly", method: "POST", body: body)
        return try JSONDecoder().decode([AcqWeek].self, from: try await checked(req))
    }

    /// Rows of an acq_* table, in the given PostgREST order.
    func acqFetch<T: Decodable>(_ table: String, order: String) async throws -> [T] {
        let req = request(path: "/rest/v1/\(table)", query: ["select": "*", "order": order])
        return try JSONDecoder().decode([T].self, from: try await checked(req))
    }

    func acqInsert<T: Decodable>(_ table: String, _ fields: [String: Any]) async throws -> T {
        let req = request(path: "/rest/v1/\(table)", method: "POST",
                          body: try JSONSerialization.data(withJSONObject: fields))
        guard let row = try JSONDecoder().decode([T].self, from: try await checked(req)).first
        else { throw AdminError.notFound }
        return row
    }

    /// Patches one row (matched on `key`, "id" by default) and returns it. NSNull clears a column.
    func acqUpdate<T: Decodable>(_ table: String, match value: String, key: String = "id",
                                 _ fields: [String: Any]) async throws -> T {
        let req = request(path: "/rest/v1/\(table)", method: "PATCH", query: [key: "eq.\(value)"],
                          body: try JSONSerialization.data(withJSONObject: fields))
        guard let row = try JSONDecoder().decode([T].self, from: try await checked(req)).first
        else { throw AdminError.notFound }
        return row
    }

    func acqDelete(_ table: String, id: UUID) async throws {
        let req = request(path: "/rest/v1/\(table)", method: "DELETE", query: ["id": "eq.\(id.uuidString)"])
        _ = try await checked(req)
    }

    func fetchFeatureUsage() async throws -> UsageSnapshot {
        let req = request(path: "/rest/v1/rpc/admin_feature_usage", method: "POST", body: Data("{}".utf8))
        return try JSONDecoder().decode(UsageSnapshot.self, from: try await checked(req))
    }

    func fetchProspects() async throws -> [CRMProspect] {
        let req = request(path: "/rest/v1/crm_prospects", query: ["select": "*", "order": "updated_at.desc"])
        return try JSONDecoder().decode([CRMProspect].self, from: try await checked(req))
    }

    /// Patches the given columns (NSNull clears one) and returns the saved row.
    func updateProspect(id: UUID, _ fields: [String: Any]) async throws -> CRMProspect {
        let body = try JSONSerialization.data(withJSONObject: fields)
        let req = request(path: "/rest/v1/crm_prospects", method: "PATCH",
                          query: ["id": "eq.\(id.uuidString)"], body: body)
        guard let row = try JSONDecoder().decode([CRMProspect].self, from: try await checked(req)).first
        else { throw AdminError.notFound }
        return row
    }

    /// Adds a prospect by hand (a creator found on social, a referral) and returns the saved row.
    func insertProspect(_ fields: [String: Any]) async throws -> CRMProspect {
        let req = request(path: "/rest/v1/crm_prospects", method: "POST",
                          body: try JSONSerialization.data(withJSONObject: fields))
        guard let row = try JSONDecoder().decode([CRMProspect].self, from: try await checked(req)).first
        else { throw AdminError.notFound }
        return row
    }

    func fetchActivities(prospectId: UUID) async throws -> [CRMActivity] {
        let req = request(path: "/rest/v1/crm_activities", query: [
            "select": "*", "prospect_id": "eq.\(prospectId.uuidString)", "order": "created_at.desc"
        ])
        return try JSONDecoder().decode([CRMActivity].self, from: try await checked(req))
    }

    func addActivity(prospectId: UUID, kind: String, subject: String? = nil, body: String?, author: String) async throws {
        var row: [String: Any] = ["prospect_id": prospectId.uuidString, "kind": kind, "author": author]
        if let subject { row["subject"] = subject }
        if let body { row["body"] = body }
        let req = request(path: "/rest/v1/crm_activities", method: "POST",
                          body: try JSONSerialization.data(withJSONObject: row))
        _ = try await checked(req)
    }

    /// Pulls new sign-ups in and moves people forward (account → onboarding, app → won).
    func syncProspects() async throws -> CRMSyncResult {
        let req = request(path: "/rest/v1/rpc/crm_sync_prospects", method: "POST", body: Data("{}".utf8))
        return try JSONDecoder().decode(CRMSyncResult.self, from: try await checked(req))
    }

    /// One email through send-team-email (Resend, from hello@bakeriapp.com).
    func sendTeamEmail(to: String, subject: String, html: String, sender: String, replyTo: String) async throws {
        let payload: [String: Any] = ["to": [to], "subject": subject, "html": html,
                                      "sender": sender, "reply_to": replyTo]
        let req = authRequest(path: "/functions/v1/send-team-email", method: "POST",
                              body: try JSONSerialization.data(withJSONObject: payload))
        struct Reply: Decodable { let ok: Bool; let results: [R]?; struct R: Decodable { let error: String? } }
        let reply = try JSONDecoder().decode(Reply.self, from: try await checked(req))
        if !reply.ok {
            throw NSError(domain: "Email", code: 0, userInfo: [NSLocalizedDescriptionKey:
                reply.results?.compactMap(\.error).first ?? "Email wasn't sent"])
        }
    }

    /// Visitors on bakeriapp.com in the last few minutes — admin_site_live().
    func fetchSiteLive(minutes: Int = 5) async throws -> LiveVisitorsCard.Live {
        let body = try JSONSerialization.data(withJSONObject: ["p_minutes": minutes])
        let req = request(path: "/rest/v1/rpc/admin_site_live", method: "POST", body: body)
        let (data, _) = try await URLSession.shared.data(for: req)
        return try JSONDecoder().decode(LiveVisitorsCard.Live.self, from: data)
    }

    // MARK: - Site promotions

    private static let torontoDay: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/Toronto")
        return f
    }()

    /// Promotions (and plan sales) that overlap the range, with the visitors their campaign tag brought.
    func fetchSitePromotions(from: Date, to: Date) async throws -> [SitePromotion] {
        let body = try JSONSerialization.data(withJSONObject: [
            "p_from": Self.torontoDay.string(from: from), "p_to": Self.torontoDay.string(from: to), "p_tz": "America/Toronto",
        ])
        let req = request(path: "/rest/v1/rpc/admin_site_promotions", method: "POST", body: body)
        let (data, _) = try await URLSession.shared.data(for: req)
        return try JSONDecoder().decode([SitePromotion].self, from: data)
    }

    /// One day's traffic by source and campaign, plus what was running.
    func fetchSiteDay(_ day: Date) async throws -> SiteDay {
        let body = try JSONSerialization.data(withJSONObject: ["p_day": Self.torontoDay.string(from: day), "p_tz": "America/Toronto"])
        let req = request(path: "/rest/v1/rpc/admin_site_day", method: "POST", body: body)
        let (data, _) = try await URLSession.shared.data(for: req)
        return try JSONDecoder().decode(SiteDay.self, from: data)
    }

    /// Adds (id nil) or updates a site_promotions row.
    func saveSitePromotion(id: String?, _ fields: [String: Any]) async throws {
        let body = try JSONSerialization.data(withJSONObject: fields)
        let req = id == nil
            ? request(path: "/rest/v1/site_promotions", method: "POST", body: body)
            : request(path: "/rest/v1/site_promotions", method: "PATCH", query: ["id": "eq.\(id!)"], body: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw NSError(domain: "SitePromotion", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"])
        }
    }

    func deleteSitePromotion(id: String) async throws {
        let req = request(path: "/rest/v1/site_promotions", method: "DELETE", query: ["id": "eq.\(id)"])
        let (_, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw NSError(domain: "SitePromotion", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"])
        }
    }

    // MARK: - Plan sales

    /// plan_sales — site-wide sales on monthly plans (Black Friday …), newest first.
    func fetchPlanSales() async throws -> [PlanSale] {
        let req = request(path: "/rest/v1/plan_sales", query: [
            "select": "id,label,percent_off,months,active,ends_at", "order": "created_at.desc",
        ])
        let (data, _) = try await URLSession.shared.data(for: req)
        return try JSONDecoder().decode([PlanSale].self, from: data)
    }

    /// Switches a sale on or off (the site, plan pages and checkout read it live).
    func setPlanSaleActive(id: String, active: Bool) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["active": active])
        let req = request(path: "/rest/v1/plan_sales", method: "PATCH", query: ["id": "eq.\(id)"], body: body)
        let (_, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw NSError(domain: "PlanSale", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"])
        }
    }

    // MARK: - Vendor plans

    /// Community Growth Partners' account ids — shown as Partners, not vendors or buyers.
    func fetchGrowthPartnerIds() async throws -> Set<UUID> {
        struct Row: Decodable { let user_id: UUID }
        let req = request(path: "/rest/v1/growth_partners", query: ["select": "user_id"])
        let (data, _) = try await URLSession.shared.data(for: req)
        return Set(try JSONDecoder().decode([Row].self, from: data).map(\.user_id))
    }

    func fetchVendorPlans() async throws -> [UUID: VendorPlan] {
        let req = request(path: "/rest/v1/vendor_plans", query: [
            "select": "user_id,tier,status,billing_interval,stripe_customer_id,stripe_subscription_id,current_period_end,trial_end,trial_used_at,cancel_at_period_end,grandfathered_starter,past_due_since,first_paid_at,lifetime_pro"
        ])
        let (data, _) = try await URLSession.shared.data(for: req)
        let rows = try JSONDecoder().decode([VendorPlan].self, from: data)
        return Dictionary(uniqueKeysWithValues: rows.map { ($0.user_id, $0) })
    }

    // MARK: - Real-time presence

    /// Web app heartbeats (web_presence, ~1/min while a tab is open and
    /// visible) — user id → last seen. The iPhone app's are fetchPresence().
    func fetchWebPresence() async throws -> [UUID: Date] {
        let req = request(path: "/rest/v1/web_presence", query: [
            "select": "user_id,last_seen_at"
        ])
        let (data, _) = try await URLSession.shared.data(for: req)
        struct Row: Codable { let user_id: UUID; let last_seen_at: String }
        let rows = (try? JSONDecoder().decode([Row].self, from: data)) ?? []
        var result: [UUID: Date] = [:]
        for row in rows {
            if let d = parsePresenceDate(row.last_seen_at) { result[row.user_id] = d }
        }
        return result
    }


    func fetchPresence() async throws -> [UUID: PresenceInfo] {
        let req = request(path: "/rest/v1/user_presence", query: [
            "select": "user_id,last_seen_at,app_version"
        ])
        let (data, _) = try await URLSession.shared.data(for: req)
        struct Row: Codable { let user_id: UUID; let last_seen_at: String; let app_version: String? }
        let rows = (try? JSONDecoder().decode([Row].self, from: data)) ?? []
        var result: [UUID: PresenceInfo] = [:]
        for row in rows {
            if let d = parsePresenceDate(row.last_seen_at) {
                result[row.user_id] = PresenceInfo(lastSeenAt: d, appVersion: row.app_version)
            }
        }
        return result
    }

    // PostgREST returns TIMESTAMPTZ as "2026-06-12T17:55:14.323+00:00" (not Z).
    // ISO8601DateFormatter silently fails on +00:00 + fractional seconds together,
    // so normalise to Z first.
    private func parsePresenceDate(_ s: String) -> Date? {
        let z = s
            .replacingOccurrences(of: "+00:00", with: "Z")
            .replacingOccurrences(of: "-00:00", with: "Z")
        let withFrac = ISO8601DateFormatter()
        withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFrac.date(from: z) { return d }
        let noFrac = ISO8601DateFormatter()
        noFrac.formatOptions = [.withInternetDateTime]
        return noFrac.date(from: z)
    }

    // MARK: - Single-user lookup (for cross-navigation from order counterparts)

    func fetchUser(id: UUID) async throws -> AdminUser? {
        let authReq    = authRequest(path: "/auth/v1/admin/users/\(id.uuidString)")
        let profileReq = request(path: "/rest/v1/profiles", query: [
            "id": "eq.\(id.uuidString)",
            "select": "id,user_name,email,business_name,bio,location,specialty_tags,community_handle,follower_count,following_count,baker_type,marketplace_onboarded,updated_at"
        ])
        let planReq = request(path: "/rest/v1/vendor_plans", query: [
            "user_id": "eq.\(id.uuidString)",
            "select": "user_id,tier,status,billing_interval,stripe_customer_id,stripe_subscription_id,current_period_end,trial_end,trial_used_at,cancel_at_period_end,grandfathered_starter,past_due_since,first_paid_at,lifetime_pro"
        ])
        async let authFetch    = URLSession.shared.data(for: authReq)
        async let profileFetch = URLSession.shared.data(for: profileReq)
        // The plan decides whether they completed sign-up (AdminUser.signedUpAt)
        // and what Plan shows, so it must load wherever a user is opened.
        async let planFetch    = checked(planReq)
        async let partnerFetch = fetchGrowthPartnerIds()
        let (authData, _)    = try await authFetch
        let (profileData, _) = try await profileFetch
        guard let auth = try? JSONDecoder().decode(AuthUserRecord.self, from: authData) else { return nil }
        let profile = (try? JSONDecoder().decode([BakeriProfile].self, from: profileData))?.first
        let plan = try JSONDecoder().decode([VendorPlan].self, from: try await planFetch).first
        var user = AdminUser(
            id: auth.id,
            email: auth.email ?? "—",
            profile: profile,
            createdAt: parseAuthDate(auth.created_at) ?? .distantPast,
            lastSignInAt: auth.last_sign_in_at.flatMap { parseAuthDate($0) },
            isBanned: auth.banned_until != nil
        )
        user.plan = plan
        user.isPartner = (try? await partnerFetch)?.contains(auth.id) ?? false
        user.isForumMember = auth.user_metadata?.signup_source == "community"
        let presence = try? await fetchPresence()
        user.lastSeenAt = presence?[auth.id]?.lastSeenAt
        user.appVersion = presence?[auth.id]?.appVersion
        user.webLastSeenAt = (try? await fetchWebPresence())?[auth.id]
        return user
    }

    private func parseAuthDate(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: s) { return d }
        if let dot = s.range(of: "."), let z = s.range(of: "Z", options: .backwards) {
            let frac = String(s[dot.upperBound..<z.lowerBound])
            if frac.count > 3 {
                let trimmed = String(s[..<dot.upperBound]) + String(frac.prefix(3)) + "Z"
                f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                return f.date(from: trimmed)
            }
        }
        return nil
    }

    // MARK: - Per-user listing drill-down

    func fetchListingsForUser(userId: UUID) async throws -> [MarketplaceListing] {
        let req = request(path: "/rest/v1/menu_items", query: [
            "user_id": "eq.\(userId.uuidString)",
            "order":   "updated_at.desc",
            "select":  "id,user_id,name,item_description,category,default_price,is_active,listing_kind,available_qty_today,marketplace_price_from,lead_days,is_listed_in_marketplace,created_at,updated_at"
        ])
        let (data, _) = try await URLSession.shared.data(for: req)
        return (try? JSONDecoder().decode([MarketplaceListing].self, from: data)) ?? []
    }

    // MARK: - Per-user support history

    func fetchFeedbackForUser(userId: UUID) async throws -> [FeedbackTicket] {
        let req = request(path: "/rest/v1/feedback", query: [
            "user_id": "eq.\(userId.uuidString)",
            "order":   "created_at.desc",
            "select":  "id,user_id,category,message,app_version,os_version,created_at,admin_status,assigned_to"
        ])
        let (data, _) = try await URLSession.shared.data(for: req)
        return (try? JSONDecoder().decode([FeedbackTicket].self, from: data)) ?? []
    }

    func fetchListingStatsForUser(userId: UUID) async throws -> (total: Int, active: Int, marketplace: Int) {
        let req = request(path: "/rest/v1/menu_items", query: [
            "user_id": "eq.\(userId.uuidString)",
            "select":  "is_active,is_listed_in_marketplace"
        ])
        let (data, _) = try await URLSession.shared.data(for: req)
        struct Row: Codable { let is_active: Bool?; let is_listed_in_marketplace: Bool? }
        let rows = (try? JSONDecoder().decode([Row].self, from: data)) ?? []
        return (
            rows.count,
            rows.filter { $0.is_active == true }.count,
            rows.filter { $0.is_listed_in_marketplace == true }.count
        )
    }

    // MARK: - User order history

    func fetchOrdersForBaker(userId: UUID) async throws -> [AdminOrder] {
        let req = request(path: "/rest/v1/orders", query: [
            "user_id": "eq.\(userId.uuidString)",
            "deleted_at": "is.null",
            "order": "created_at.desc",
            "select": "id,user_id,order_name,customer_name,buyer_display_name,baker_display_name,buyer_profile_id,order_source,status,marketplace_status,is_paid,created_at,due_date,notes,fulfillment_type,platform_fee_cents,deposit_platform_fee_cents,payment_intent_id,deposit_payment_intent_id"
        ])
        let (data, _) = try await URLSession.shared.data(for: req)
        return (try? JSONDecoder().decode([AdminOrder].self, from: data)) ?? []
    }

    func fetchOrdersForBuyer(userId: UUID) async throws -> [AdminOrder] {
        let req = request(path: "/rest/v1/orders", query: [
            "buyer_profile_id": "eq.\(userId.uuidString)",
            "deleted_at": "is.null",
            "order": "created_at.desc",
            "select": "id,user_id,order_name,customer_name,buyer_display_name,baker_display_name,buyer_profile_id,order_source,status,marketplace_status,is_paid,created_at,due_date,notes,fulfillment_type,platform_fee_cents,deposit_platform_fee_cents,payment_intent_id,deposit_payment_intent_id"
        ])
        let (data, _) = try await URLSession.shared.data(for: req)
        return (try? JSONDecoder().decode([AdminOrder].self, from: data)) ?? []
    }

    func fetchOrderItems(orderId: UUID) async throws -> [AdminOrderItem] {
        let req = request(path: "/rest/v1/order_items", query: [
            "order_id": "eq.\(orderId.uuidString)",
            "deleted_at": "is.null",
            "select": "id,custom_name,quantity,unit,price_per_unit,notes"
        ])
        let (data, _) = try await URLSession.shared.data(for: req)
        return (try? JSONDecoder().decode([AdminOrderItem].self, from: data)) ?? []
    }

    // MARK: - All orders (platform-wide)

    func fetchAllOrders(statusFilter: String? = nil, limit: Int = 200) async throws -> [AdminOrder] {
        var query: [String: String] = [
            "deleted_at": "is.null",
            "order":      "created_at.desc",
            "limit":      "\(limit)",
            "select":     "id,user_id,order_name,customer_name,buyer_display_name,baker_display_name,buyer_profile_id,order_source,status,marketplace_status,is_paid,created_at,due_date,notes,fulfillment_type,platform_fee_cents,deposit_platform_fee_cents,payment_intent_id,deposit_payment_intent_id"
        ]
        if let s = statusFilter { query["marketplace_status"] = "eq.\(s)" }
        let req = request(path: "/rest/v1/orders", query: query)
        let (data, _) = try await URLSession.shared.data(for: req)
        var orders = (try? JSONDecoder().decode([AdminOrder].self, from: data)) ?? []
        // Manual orders don't store baker_display_name in the DB — resolve from profiles
        let bakerIds = Array(Set(orders.compactMap { ($0.baker_display_name ?? "").isEmpty ? $0.user_id : nil }))
        if !bakerIds.isEmpty, let profileMap = try? await fetchProfilesForUsers(bakerIds) {
            orders = orders.map { order in
                guard (order.baker_display_name ?? "").isEmpty else { return order }
                var o = order
                if let p = profileMap[order.user_id] {
                    o.baker_display_name = p.business_name ?? p.user_name
                }
                return o
            }
        }
        return orders
    }

    /// One order by id (drill-down rows open it).
    func fetchOrder(id: UUID) async throws -> AdminOrder? {
        let req = request(path: "/rest/v1/orders", query: [
            "id": "eq.\(id.uuidString)",
            "select": "id,user_id,order_name,customer_name,buyer_display_name,baker_display_name,buyer_profile_id,order_source,status,marketplace_status,is_paid,created_at,due_date,notes,fulfillment_type,platform_fee_cents,deposit_platform_fee_cents,payment_intent_id,deposit_payment_intent_id"
        ])
        let data = try await checked(req)
        guard var order = try JSONDecoder().decode([AdminOrder].self, from: data).first else { return nil }
        if (order.baker_display_name ?? "").isEmpty, let p = try? await fetchProfilesForUsers([order.user_id])[order.user_id] {
            order.baker_display_name = p.business_name ?? p.user_name
        }
        return order
    }

    // MARK: - Drill-downs (Drill.swift)

    /// The rows behind a number: admin_drill(metric, from, to, key).
    func fetchDrill(metric: String, from: Date?, to: Date?, key: String?) async throws -> [DrillRow] {
        let iso = ISO8601DateFormatter()
        let params: [String: Any] = [
            "p_metric": metric,
            "p_from": from.map { iso.string(from: $0) } ?? NSNull(),
            "p_to": to.map { iso.string(from: $0) } ?? NSNull(),
            "p_key": key ?? NSNull(),
            "p_tz": "America/Toronto"
        ]
        let req = request(path: "/rest/v1/rpc/admin_drill", method: "POST",
                          body: try JSONSerialization.data(withJSONObject: params))
        return try JSONDecoder().decode([DrillRow].self, from: try await checked(req))
    }

    /// One vendor's actual money, all time, from Stripe (admin-platform-revenue
    /// with user_id). Manual-only vendors come back all zero.
    func fetchUserStripeSummary(userId: UUID) async throws -> UserStripeSummary {
        let req = authRequest(path: "/functions/v1/admin-platform-revenue", method: "POST",
                              body: try JSONSerialization.data(withJSONObject: ["user_id": userId.uuidString]))
        return try JSONDecoder().decode(UserStripeSummary.self, from: try await checked(req))
    }

    /// The Stripe balance transactions behind Bakerï revenue, one row each.
    func fetchRevenueLines(category: String, from: Date?, to: Date?) async throws -> [DrillRow] {
        let iso = ISO8601DateFormatter()
        let params: [String: Any] = [
            "from": from.map { iso.string(from: $0) } ?? NSNull(),
            "to": to.map { iso.string(from: $0) } ?? NSNull(),
            "tz": TimeZone.current.identifier,
            "detail": category
        ]
        let req = authRequest(path: "/functions/v1/admin-platform-revenue", method: "POST",
                              body: try JSONSerialization.data(withJSONObject: params))
        struct Out: Decodable { var lines: [DrillRow]? }
        return try JSONDecoder().decode(Out.self, from: try await checked(req)).lines ?? []
    }

    // MARK: - Order messages (read-only thread for admin view)

    func fetchOrderMessages(orderId: UUID) async throws -> [AdminOrderMessage] {
        let req = request(path: "/rest/v1/order_messages", query: [
            "order_id": "eq.\(orderId.uuidString)",
            "order":    "created_at.asc",
            "select":   "id,sender_profile_id,message,created_at"
        ])
        let (data, _) = try await URLSession.shared.data(for: req)
        return (try? JSONDecoder().decode([AdminOrderMessage].self, from: data)) ?? []
    }

    // MARK: - Order audit log

    func fetchOrderAuditLog(orderId: UUID) async throws -> [AdminOrderAction] {
        let req = request(path: "/rest/v1/admin_order_actions", query: [
            "order_id": "eq.\(orderId.uuidString)",
            "order":    "created_at.asc",
            "select":   "id,order_id,action_type,reason,refund_requested,created_at"
        ])
        let (data, _) = try await URLSession.shared.data(for: req)
        return (try? JSONDecoder().decode([AdminOrderAction].self, from: data)) ?? []
    }

    // MARK: - Cancel order

    func cancelOrder(orderId: UUID, reason: String, refundRequested: Bool) async throws {
        struct Params: Encodable {
            let p_order_id: String
            let p_reason: String
            let p_refund_requested: Bool
        }
        let body = try JSONEncoder().encode(Params(
            p_order_id: orderId.uuidString,
            p_reason: reason,
            p_refund_requested: refundRequested
        ))
        let req = request(path: "/rest/v1/rpc/admin_cancel_order", method: "POST", body: body)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            if let body = String(data: data, encoding: .utf8), body.contains("order_not_cancellable") {
                throw AdminError.orderNotCancellable
            }
            throw AdminError.updateFailed
        }
    }

    // MARK: - Suspend baker (auto-cancels pending orders, then bans in Auth)

    func suspendBaker(bakerId: UUID, reason: String) async throws -> Int {
        struct Params: Encodable { let p_baker_id: String; let p_reason: String }
        let body = try JSONEncoder().encode(Params(p_baker_id: bakerId.uuidString, p_reason: reason))
        let rpcReq = request(path: "/rest/v1/rpc/admin_suspend_baker", method: "POST", body: body)
        let (rpcData, rpcResponse) = try await URLSession.shared.data(for: rpcReq)
        guard let http = rpcResponse as? HTTPURLResponse, (200...299).contains(http.statusCode)
        else { throw AdminError.updateFailed }
        let cancelledCount = (try? JSONDecoder().decode(Int.self, from: rpcData)) ?? 0
        try await banUser(id: bakerId)
        return cancelledCount
    }

    // MARK: - Per-user order financial metrics

    func fetchOrderMetricsForUser(userId: UUID, isBaker: Bool) async throws -> UserOrderMetrics {
        let filterKey = isBaker ? "user_id" : "buyer_profile_id"
        let ordersReq = request(path: "/rest/v1/orders", query: [
            filterKey:    "eq.\(userId.uuidString)",
            "deleted_at": "is.null",
            "select":     "id,order_source,is_paid"
        ])
        let (ordersData, _) = try await URLSession.shared.data(for: ordersReq)
        struct OrderRow: Codable { let id: UUID; let order_source: String; let is_paid: Bool? }
        let orders = (try? JSONDecoder().decode([OrderRow].self, from: ordersData)) ?? []
        guard !orders.isEmpty else { return UserOrderMetrics() }

        let idList = orders.map { $0.id.uuidString }.joined(separator: ",")
        let itemsReq = request(path: "/rest/v1/order_items", query: [
            "order_id":   "in.(\(idList))",
            "deleted_at": "is.null",
            "select":     "order_id,price_per_unit,quantity"
        ])
        let (itemsData, _) = try await URLSession.shared.data(for: itemsReq)
        struct ItemRow: Codable { let order_id: UUID; let price_per_unit: Double?; let quantity: Int? }
        let items = (try? JSONDecoder().decode([ItemRow].self, from: itemsData)) ?? []

        var totalValue = 0.0
        for item in items {
            let line = (item.price_per_unit ?? 0) * Double(item.quantity ?? 1)
            totalValue += line
        }
        return UserOrderMetrics(totalOrderValue: totalValue)
    }

    // MARK: - Dashboard stats

    func fetchDashboardStats() async throws -> BakeriDashboardStats {
        async let profiles    = (try? fetchProfiles()) ?? []
        async let orders      = (try? fetchMarketplaceOrders()) ?? []
        async let tickets     = (try? fetchFeedback()) ?? []
        async let listings    = (try? fetchListings()) ?? []
        async let teamIDs     = (try? fetchTeamAccountIDs()) ?? []

        // Team accounts (our own shops and tests) aren't customers.
        let (allP, allO, t, allL, team) = await (profiles, orders, tickets, listings, teamIDs)
        let p = allP.filter { !team.contains($0.id) }
        let o = allO.filter { !team.contains($0.user_id) }
        let l = allL.filter { !team.contains($0.user_id) }

        var s = BakeriDashboardStats()
        // Users = completed sign-ups (the same people the Users list shows).
        // Not Growth Partners, abandoned sign-ups or team accounts.
        let users = (try? await fetchDrill(metric: "users", from: nil, to: nil, key: nil)) ?? []
        let bakers = (try? await fetchDrill(metric: "users", from: nil, to: nil, key: "bakers")) ?? []
        s.totalUsers  = users.count
        s.totalBakers = bakers.count
        s.totalBuyers = users.count - bakers.count

        s.readyNowListings  = l.filter { $0.listing_kind == "ready_now" }.count
        s.preOrderListings  = l.filter { $0.listing_kind == "preorder"  }.count
        s.customListings    = l.filter { $0.listing_kind == "custom"    }.count
        s.activeListings    = l.count

        let marketplaceOrders = o.filter { $0.order_source == "marketplace" }
        s.pendingOrders   = marketplaceOrders.filter { $0.marketplace_status == "pending" }.count
        s.openTickets      = t.filter { $0.admin_status == nil || $0.admin_status == "open" }.count
        s.resolvedTickets  = t.filter { $0.admin_status == "resolved" || $0.admin_status == "archived" }.count
        s.escalatedTickets = t.filter { $0.admin_status == "escalated" }.count
        var cats: [String: Int] = [:]
        for ticket in t { cats[ticket.category, default: 0] += 1 }
        s.ticketsByCategory = cats


        return s
    }
}

// MARK: - Errors

enum AdminError: LocalizedError {
    case notFound, updateFailed, decodeFailed, orderNotCancellable

    var errorDescription: String? {
        switch self {
        case .notFound:            return "Record not found"
        case .updateFailed:        return "Update failed — check your service role key"
        case .decodeFailed:        return "Unexpected response format"
        case .orderNotCancellable: return "Order cannot be cancelled (already completed or cancelled)"
        }
    }
}

/// A vendor's actual money from Stripe (see fetchUserStripeSummary).
struct UserStripeSummary: Decodable {
    struct Totals: Decodable {
        var revenue: Double, fees: Double, subscriptions: Double, bakeri_costs: Double
        var referral_payouts: Double, stripe_fees_on_sales: Double, sales: Double
    }
    struct Line: Decodable { var id: String; var kind: String; var title: String; var subtitle: String?; var value: Double; var at: String? }
    var stripe_account: String?
    var stripe_customer: String?
    var totals: Totals
    var lines: [Line]

    /// The lines of some kinds as drill-down rows: revenue | bakeri_cost |
    /// referral_payout | sale | stripe_fee_on_sale.
    func rows(_ kinds: Set<String>) -> [DrillRow] {
        lines.filter { kinds.contains($0.kind) }.map {
            var r = DrillRow(id: $0.id, title: $0.title, subtitle: $0.subtitle, value: $0.value)
            r.at = $0.at
            return r
        }
    }
}
