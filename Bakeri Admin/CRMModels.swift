//
//  CRMModels.swift
//  Bakeri Admin
//
//  Prospect pipeline (crm_prospects / crm_activities): everyone who signed up,
//  applied or was invited but isn't using the iPhone app yet.
//

import SwiftUI

enum CRMStage: String, CaseIterable, Identifiable {
    case new, contacted, replied, onboarding, won, lost

    var id: String { rawValue }

    var label: String {
        switch self {
        case .new:        return "New"
        case .contacted:  return "Contacted"
        case .replied:    return "Replied"
        case .onboarding: return "Onboarding"
        case .won:        return "Won"
        case .lost:       return "Lost"
        }
    }

    var hint: String {
        switch self {
        case .new:        return "Not reached out yet"
        case .contacted:  return "Emailed, no reply yet"
        case .replied:    return "In conversation"
        case .onboarding: return "Has an account, not live yet"
        case .won:        return "Using Bakerï"
        case .lost:       return "Not interested or not a fit"
        }
    }

    var color: Color {
        switch self {
        case .new:        return DS.textTertiary
        case .contacted:  return DS.info
        case .replied:    return DS.berry
        case .onboarding: return DS.warning
        case .won:        return DS.success
        case .lost:       return DS.danger
        }
    }

    /// Still being worked — counts as an open prospect.
    var isOpen: Bool { self != .won && self != .lost }
}

/// The two people working the list. Picks the email's From name and the activity author.
enum CRMTeammate: String, CaseIterable, Identifiable {
    case harvey, diana
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

struct CRMProspect: Codable, Identifiable, Hashable {
    let id: UUID
    var email: String?
    var name: String?
    var business_name: String?
    var phone: String?
    var city: String?
    var region: String?
    var instagram_url: String?
    var sources: [String]
    var user_id: UUID?
    var stage: String
    var platform: String
    var owner: String?
    var next_step: String?
    var next_step_on: String?
    var notes: String?
    var lost_reason: String?
    var first_seen_at: String?
    var last_contacted_at: String?
    var created_at: String
    var updated_at: String
    var fit: String
    var tiktok_url: String?
    var sells: String?
    var followers: Int?
    var referred_by: String?
    var fit_checks: [String]

    var crmStage: CRMStage { CRMStage(rawValue: stage) ?? .new }
    var crmFit: CRMFit { CRMFit(rawValue: fit) ?? .unsure }
    var hasEmail: Bool { !(email ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
    /// "@cookiesbysteph" from an Instagram URL or handle.
    var instagramHandle: String? { CRMSocial.handle(instagram_url) }
    var tiktokHandle: String? { CRMSocial.handle(tiktok_url) }
    /// Email, else the best social handle — what a card shows under the name.
    var contactLine: String {
        if hasEmail { return email! }
        if let h = instagramHandle { return "IG \(h)" }
        if let h = tiktokHandle { return "TikTok \(h)" }
        return "No contact yet"
    }

    var displayName: String {
        if let n = name?.trimmingCharacters(in: .whitespaces), !n.isEmpty { return n }
        if let b = business_name, !b.isEmpty { return b }
        return email ?? instagramHandle ?? tiktokHandle ?? "Unnamed"
    }

    /// For "Hi {{name}}" — first word of the name, else "there".
    var firstName: String {
        guard let n = name?.trimmingCharacters(in: .whitespaces), !n.isEmpty,
              let first = n.split(separator: " ").first else { return "there" }
        return String(first).capitalized
    }

    var location: String? {
        let parts = [city, region].compactMap { $0?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    var hasAccount: Bool { user_id != nil }
    var lastContacted: Date? { CRMDate.parse(last_contacted_at) }
    var firstSeen: Date? { CRMDate.parse(first_seen_at) }
    var nextStepDate: Date? { next_step_on.flatMap { CRMDate.day.date(from: $0) } }
    var isNextStepDue: Bool {
        guard let d = nextStepDate else { return false }
        return d <= Calendar.current.startOfDay(for: Date())
    }

    func matches(_ query: String) -> Bool {
        [name, business_name, email, city, region, notes, next_step, instagram_url, tiktok_url, sells, referred_by]
            .compactMap { $0 }.contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

struct CRMActivity: Codable, Identifiable {
    let id: UUID
    let prospect_id: UUID
    let kind: String
    let subject: String?
    let body: String?
    let author: String
    let created_at: String

    var date: Date? { CRMDate.parse(created_at) }

    var icon: String {
        switch kind {
        case "email": return "envelope.fill"
        case "call":  return "phone.fill"
        case "stage": return "arrow.right.circle.fill"
        default:      return "note.text"
        }
    }
}

struct CRMSyncResult: Decodable {
    let inserted: Int
    let moved_to_onboarding: Int
    let moved_to_won: Int
}

enum CRMSource {
    static func label(_ s: String) -> String {
        switch s {
        case "vendor_application":       return "Vendor application"
        case "beta_invite":              return "Beta invite"
        case "beta_reminder":            return "Beta reminder"
        case "invite_application":       return "Invite request"
        case "invite_application_60day": return "60-day invite"
        case "waitlist":                 return "Waitlist"
        case "artisan_application":      return "Artisan application"
        case "account_no_app":           return "Account, no app"
        case "manual":                   return "Added by hand"
        case "creator_outreach":         return "Creator outreach"
        case "referral":                 return "Referral"
        case "inbound":                  return "Came to us"
        default:                         return s
        }
    }
}

// MARK: - Creator fit

/// Who Bakerï is going after now: creators like Cookies by Steph, not the
/// tools-era sign-ups the pipeline was first filled from.
enum CRMFit: String, CaseIterable, Identifiable {
    case creator, unsure, tools
    var id: String { rawValue }
    var label: String {
        switch self {
        case .creator: return "Creator"
        case .unsure:  return "Not sure yet"
        case .tools:   return "Tools-era"
        }
    }
    var color: Color {
        switch self {
        case .creator: return DS.berry
        case .unsure:  return DS.gold
        case .tools:   return DS.tan
        }
    }
}

/// The "is this another Steph?" checklist.
enum CRMFitCheck: String, CaseIterable, Identifiable {
    case social_following, sells_drops, link_in_bio, takes_preorders, ships_or_digital
    var id: String { rawValue }
    var label: String {
        switch self {
        case .social_following: return "Active social following"
        case .sells_drops:      return "Sells in drops or small batches"
        case .link_in_bio:      return "Already sells from a link in bio"
        case .takes_preorders:  return "Takes pre-orders or custom orders"
        case .ships_or_digital: return "Ships or sells digital products"
        }
    }
}

enum CRMSocial {
    /// "https://instagram.com/cookiesbysteph/" or "cookiesbysteph" → "@cookiesbysteph".
    static func handle(_ raw: String?) -> String? {
        guard var s = raw?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        if let url = URL(string: s), let host = url.host, !host.isEmpty {
            s = url.path.split(separator: "/").first.map(String.init) ?? s
        }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "@/ "))
        return s.isEmpty ? nil : "@" + s
    }

    static func instagramURL(_ raw: String?) -> URL? {
        handle(raw).flatMap { URL(string: "https://instagram.com/\($0.dropFirst())") }
    }

    static func tiktokURL(_ raw: String?) -> URL? {
        handle(raw).flatMap { URL(string: "https://www.tiktok.com/\($0)") }
    }
}

enum CRMDate {
    static let day: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Postgres timestamptz ("2026-11-04T19:00:00.123456+00:00"); fractions trimmed to ms.
    static func parse(_ s: String?) -> Date? {
        guard var s else { return nil }
        if let r = s.range(of: #"\.\d+"#, options: .regularExpression) {
            s.replaceSubrange(r, with: "." + s[r].dropFirst().prefix(3).padding(toLength: 3, withPad: "0", startingAt: 0))
        }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    static func relative(_ d: Date?) -> String {
        guard let d else { return "—" }
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f.localizedString(for: d, relativeTo: Date())
    }
}

/// Email templates for the composer. {{name}} = first name, {{business}} = business name,
/// {{sender}} = whoever is sending.
struct CRMTemplate: Identifiable, Hashable {
    let id: String
    let title: String
    let subject: String
    let body: String

    static let all: [CRMTemplate] = [
        CRMTemplate(
            id: "android",
            title: "Android / no iPhone",
            subject: "Bakerï works on Android too",
            body: """
            Hi {{name}},

            Thanks again for signing up for Bakerï. We know a lot of bakers couldn't install our iPhone app, so we wanted to make sure you knew: everything now works right in your browser, on Android phones and any computer.

            You can create your account and build your storefront here: https://bakeriapp.com/app/signup

            It takes about ten minutes, and if you'd like a hand getting set up, just reply to this email and we'll walk you through it.

            {{sender}}
            Bakerï
            """),
        CRMTemplate(
            id: "finish",
            title: "Finish setting up",
            subject: "Your Bakerï storefront is almost ready",
            body: """
            Hi {{name}},

            You created your Bakerï account but haven't launched your storefront yet. Is there anything we can help with?

            You can pick up where you left off on the web at https://bakeriapp.com/app, or on your iPhone with the Bakerï app.

            Reply to this email any time and we'll help you get live.

            {{sender}}
            Bakerï
            """),
        CRMTemplate(
            id: "checkin",
            title: "Friendly check-in",
            subject: "Still interested in Bakerï?",
            body: """
            Hi {{name}},

            You showed interest in Bakerï a little while ago and we wanted to check in. Bakerï gives you one link for your storefront, orders, payments and custom requests, and it now works on iPhone, Android and the web.

            Would you like us to help you get set up? Just reply to this email.

            {{sender}}
            Bakerï
            """),
        CRMTemplate(id: "blank", title: "Blank", subject: "", body: "Hi {{name}},\n\n\n\n{{sender}}\nBakerï"),
    ]

    static func fill(_ text: String, for p: CRMProspect, sender: CRMTeammate) -> String {
        text.replacingOccurrences(of: "{{name}}", with: p.firstName)
            .replacingOccurrences(of: "{{business}}", with: p.business_name ?? "your bakery")
            .replacingOccurrences(of: "{{sender}}", with: sender.label)
    }

    /// Plain text → simple email HTML: escaped paragraphs, line breaks, links.
    static func html(from text: String) -> String {
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
             .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
        }
        let paragraphs = text.components(separatedBy: "\n\n").map { para -> String in
            var p = esc(para.trimmingCharacters(in: .newlines))
            p = p.replacingOccurrences(of: #"(https?://[^\s<]+)"#, with: "<a href=\"$1\" style=\"color:#3B7EED\">$1</a>",
                                       options: .regularExpression)
            return "<p style=\"margin:0 0 16px\">\(p.replacingOccurrences(of: "\n", with: "<br>"))</p>"
        }
        return """
        <div style="font-family:-apple-system,Helvetica,Arial,sans-serif;font-size:15px;line-height:1.5;color:#1C1C1E;max-width:560px">\(paragraphs.joined())</div>
        """
    }
}
