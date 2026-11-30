//
//  DesignSystem.swift
//  Bakeri Admin
//
//  Design tokens — Bakeri Classic: ink, cream, tan-grey, ice, gold,
//  with the BAKERÏ wordmark accents for charts and categories.
//

import SwiftUI

// MARK: - Hex convenience (local to this module)

extension Color {
    init(hex: String) {
        let h = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var v: UInt64 = 0
        Scanner(string: h).scanHexInt64(&v)
        self.init(
            .sRGB,
            red:     Double((v >> 16) & 0xFF) / 255,
            green:   Double((v >>  8) & 0xFF) / 255,
            blue:    Double( v        & 0xFF) / 255,
            opacity: 1
        )
    }
}

// MARK: - Tokens

enum DS {
    // ── Bakeri Classic swatches ──────────────────────────────
    static let ink              = Color(hex: "#1A130F")   // primary buttons, selection, headings
    static let inkPressed       = Color(hex: "#000000")
    static let cream            = Color(hex: "#FAF6EE")   // parchment
    static let tan              = Color(hex: "#A89B8C")   // Classic tan-grey
    static let ice              = Color(hex: "#D9E3E2")   // pale sage ice
    static let chip             = Color(hex: "#F1E9DD")   // chip fills, search fields

    // ── Wordmark accents (BAKERÏ) ────────────────────────────
    static let berry            = Color(hex: "#BC7ABD")   // E
    static let mint             = Color(hex: "#3FB8AF")   // R (deepened for legibility)
    static let pink             = Color(hex: "#FF6B8B")   // Ï

    // ── Sidebar — warm parchment panel ───────────────────────
    static let sidebarBg        = Color(hex: "#F3EDE2")
    static let sidebarBorder    = Color(hex: "#E4DACB")
    static let sidebarText      = Color(hex: "#6B5F54")
    static let sidebarTextHi    = Color(hex: "#1A130F")

    // ── Page & cards ─────────────────────────────────────────
    static let pageBg           = Color(hex: "#FAF6EE")   // cream canvas
    static let cardBg           = Color(hex: "#FFFFFF")
    static let cardBorder       = Color(hex: "#ECE3D5")   // warm hairline
    static let cardBorderStrong = Color(hex: "#DCD0BD")

    // ── Brand accent — Bakeri blue ───────────────────────────
    static let brand            = Color(hex: "#5F92E6")   // bakeriBlue: links, charts, highlights
    static let brandLight       = Color(hex: "#5F92E6").opacity(0.10)
    static let brandDark        = Color(hex: "#3F72C6")

    // ── Semantic ─────────────────────────────────────────────
    static let success          = Color(hex: "#3F9F6B")
    static let warning          = Color(hex: "#C97A18")
    static let danger           = Color(hex: "#D06767")
    static let info             = Color(hex: "#3FB8AF")
    static let gold             = Color(hex: "#C49A6C")   // Classic gold

    // ── Text ─────────────────────────────────────────────────
    static let textPrimary      = Color(hex: "#1A130F")
    static let textSecondary    = Color(hex: "#6B5F54")
    static let textTertiary     = Color(hex: "#948577")

    // ── Type ─────────────────────────────────────────────────
    static func display(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .default)
    }
}

// MARK: - Card modifier

struct CardStyle: ViewModifier {
    var padding: CGFloat = 20
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(DS.cardBg)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(DS.cardBorder, lineWidth: 1))
            .shadow(color: DS.ink.opacity(0.04), radius: 1, x: 0, y: 1)
            .shadow(color: DS.ink.opacity(0.05), radius: 10, x: 0, y: 4)
    }
}

extension View {
    func cardStyle(padding: CGFloat = 20) -> some View { modifier(CardStyle(padding: padding)) }
}

// MARK: - Buttons

/// Solid black pill — the Bakeri primary button.
struct InkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(configuration.isPressed ? DS.inkPressed : DS.ink, in: Capsule())
    }
}

/// White pill with a warm hairline — the Bakeri secondary button.
struct OutlineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(DS.textPrimary)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(configuration.isPressed ? DS.chip : DS.cardBg, in: Capsule())
            .overlay(Capsule().strokeBorder(DS.cardBorderStrong, lineWidth: 1))
    }
}

extension ButtonStyle where Self == InkButtonStyle { static var ink: InkButtonStyle { .init() } }
extension ButtonStyle where Self == OutlineButtonStyle { static var outline: OutlineButtonStyle { .init() } }

// MARK: - Page header

/// Large page title with an optional subtitle, used at the top of each screen.
struct PageTitle: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(DS.display(28, .bold))
                .tracking(-0.6)
                .foregroundStyle(DS.textPrimary)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(DS.textSecondary)
            }
        }
    }
}

// MARK: - Section label

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.9)
            .foregroundStyle(DS.textTertiary)
    }
}

// MARK: - Avatar / initials

struct InitialsAvatar: View {
    let name: String
    var size: CGFloat = 40
    var cornerRadius: CGFloat = 10
    var color: Color = DS.brand

    private var initials: String {
        let parts = name.split(separator: " ")
        if parts.count >= 2 { return "\(parts[0].prefix(1))\(parts[1].prefix(1))".uppercased() }
        return String(name.prefix(2)).uppercased()
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(color.opacity(0.13))
                .frame(width: size, height: size)
            Text(initials)
                .font(.system(size: size * 0.36, weight: .bold))
                .foregroundStyle(color)
        }
    }
}

// MARK: - Status badge (user account)

struct UserStatusBadge: View {
    let status: UserAccountStatus
    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(status.color).frame(width: 6, height: 6)
            Text(status.label).font(.system(size: 11, weight: .medium))
        }
        .foregroundStyle(status.color)
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(status.color.opacity(0.10))
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(status.color.opacity(0.20), lineWidth: 0.5))
    }
}

// MARK: - Role badge

struct RoleBadge: View {
    let isBaker: Bool
    var abandonedSignup: Bool = false
    var isPartner: Bool = false
    var isForumMember: Bool = false
    var body: some View {
        if isForumMember {
            HStack(spacing: 4) {
                Image(systemName: "bubble.left.and.bubble.right.fill").font(.system(size: 9, weight: .bold))
                Text("Forum").font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(DS.textSecondary)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(DS.textSecondary.opacity(0.10))
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(DS.textSecondary.opacity(0.25), lineWidth: 0.5))
            .help("Bakeri Community forum member — no shop plan")
        } else if isPartner {
            HStack(spacing: 4) {
                Image(systemName: "person.2.fill").font(.system(size: 9, weight: .bold))
                Text("Partner").font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(DS.info)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(DS.info.opacity(0.10))
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(DS.info.opacity(0.25), lineWidth: 0.5))
            .help("Community Growth Partner — see Growth Partners")
        } else if abandonedSignup {
            HStack(spacing: 4) {
                Image(systemName: "hourglass").font(.system(size: 9, weight: .bold))
                Text("Abandoned sign-up").font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(DS.warning)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(DS.warning.opacity(0.10))
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(DS.warning.opacity(0.25), lineWidth: 0.5))
            .help("Started signing up but never completed it — not a user")
        } else {
            badge
        }
    }

    private var badge: some View {
        HStack(spacing: 4) {
            Image(systemName: isBaker ? "oven.fill" : "cart.fill")
                .font(.system(size: 9, weight: .bold))
            Text(isBaker ? "Baker" : "Buyer")
                .font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(isBaker ? DS.brand : DS.info)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background((isBaker ? DS.brand : DS.info).opacity(0.10))
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder((isBaker ? DS.brand : DS.info).opacity(0.25), lineWidth: 0.5))
    }
}

// MARK: - Stripe connect status badge

struct StripeStatusBadge: View {
    let connected: Bool
    let started: Bool

    private var color: Color {
        if connected { return DS.success }
        if started { return DS.warning }
        return DS.textTertiary
    }
    private var label: String {
        if connected { return "Connected" }
        if started { return "In Progress" }
        return "Not Connected"
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: connected ? "checkmark.circle.fill" : (started ? "clock.fill" : "xmark.circle.fill"))
                .font(.system(size: 9, weight: .bold))
            Text(label).font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(color.opacity(0.10))
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(color.opacity(0.25), lineWidth: 0.5))
    }
}

// MARK: - Plan badge

struct PlanBadge: View {
    let kind: PlanBadgeKind

    private var color: Color {
        switch kind {
        case .pro:         return DS.brand
        case .starter:     return DS.success
        case .freeStarter: return DS.textSecondary
        case .none:        return DS.textTertiary
        }
    }
    private var label: String {
        switch kind {
        case .pro:         return "Pro"
        case .starter:     return "Starter"
        case .freeStarter: return "Free Starter"
        case .none:        return "No Plan"
        }
    }

    var body: some View {
        Text(label)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.10))
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.25), lineWidth: 0.5))
    }
}

// MARK: - Ticket urgency badge

struct UrgencyBadge: View {
    let urgency: TicketUrgency
    var body: some View {
        Text(urgency.label)
            .font(.system(size: 10, weight: .bold))
            .tracking(0.4)
            .foregroundStyle(urgency.color)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(urgency.color.opacity(0.10))
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(urgency.color.opacity(0.25), lineWidth: 0.5))
    }
}

// MARK: - Ticket status badge

struct TicketStatusBadge: View {
    let status: TicketStatus
    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(status.color).frame(width: 6, height: 6)
            Text(status.label).font(.system(size: 11, weight: .medium))
        }
        .foregroundStyle(status.color)
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(status.color.opacity(0.10))
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(status.color.opacity(0.20), lineWidth: 0.5))
    }
}

// MARK: - Listing kind badge

struct ListingKindBadge: View {
    let kind: ListingKind
    var body: some View {
        Text(kind.label)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(kind.color)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(kind.color.opacity(0.10))
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(kind.color.opacity(0.30), lineWidth: 0.5))
    }
}

// MARK: - Live indicator

struct LiveIndicator: View {
    @State private var pulsing = false
    var body: some View {
        HStack(spacing: 4) {
            ZStack {
                Circle().fill(DS.success.opacity(0.30)).frame(width: 10, height: 10)
                    .scaleEffect(pulsing ? 1.6 : 1.0).opacity(pulsing ? 0 : 1)
                Circle().fill(DS.success).frame(width: 6, height: 6)
            }
            Text("LIVE")
                .font(.system(size: 9, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(DS.success)
        }
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(DS.success.opacity(0.10))
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(DS.success.opacity(0.20), lineWidth: 0.5))
        .onAppear {
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: false)) { pulsing = true }
        }
    }
}

// MARK: - Wide lists

extension View {
    /// A list or table wider than its panel scrolls sideways instead of being
    /// cut off: it's at least `minWidth` wide, and fills the panel when wider.
    func scrollsHorizontally(minWidth: CGFloat) -> some View {
        ScrollView(.horizontal) {
            self.containerRelativeFrame(.horizontal) { width, _ in max(width, minWidth) }
        }
    }
}

// MARK: - KPI Stat Card

struct KPICard: View {
    let title: String
    let value: String
    let subtitle: String?
    var icon: String = "chart.bar.fill"
    var iconColor: Color = DS.brand
    var trend: Double? = nil
    var action: (() -> Void)? = nil
    /// What the number is made of — clicking the card opens it (Drill.swift).
    var drill: DrillTarget? = nil

    @State private var isHovering = false

    var body: some View {
        if let drill {
            content.onHover { isHovering = $0 }.drill(drill)
        } else if let action {
            Button(action: action) { content }
                .buttonStyle(.plain)
                .onHover { isHovering = $0 }
        } else {
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                HStack(spacing: 7) {
                    ZStack {
                        Circle()
                            .fill(iconColor.opacity(0.12))
                            .frame(width: 28, height: 28)
                        Image(systemName: icon)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(iconColor)
                    }
                    Text(title.uppercased())
                        .font(.system(size: 9, weight: .bold))
                        .tracking(0.7)
                        .foregroundStyle(DS.textTertiary)
                }
                Spacer()
                if let t = trend {
                    HStack(spacing: 2) {
                        Image(systemName: t >= 0 ? "arrow.up.right" : "arrow.down.right")
                            .font(.system(size: 9, weight: .bold))
                        Text(String(format: "%.1f%%", abs(t)))
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(t >= 0 ? DS.success : DS.danger)
                } else if action != nil || drill != nil {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(isHovering ? DS.ink : DS.textTertiary)
                }
            }
            .padding(.bottom, 14)

            Text(value)
                .font(DS.display(28, .bold))
                .tracking(-0.5)
                .monospacedDigit()
                .foregroundStyle(DS.textPrimary)

            if let sub = subtitle {
                Text(sub)
                    .font(.system(size: 11))
                    .foregroundStyle(DS.textSecondary)
                    .padding(.top, 4)
            }
        }
        .cardStyle()
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(isHovering ? DS.ink.opacity(0.35) : Color.clear, lineWidth: 1.5))
    }
}

// MARK: - Empty state placeholder

struct EmptyDetailView: View {
    let icon: String
    let message: String
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 48))
                .foregroundStyle(DS.textTertiary)
            Text(message)
                .font(.title3)
                .foregroundStyle(DS.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DS.pageBg)
    }
}

// MARK: - Confirm Destructive Sheet

struct ConfirmDestructiveSheet: View {
    let title: String
    let message: String
    let confirmLabel: String
    var requiresReason: Bool = false
    @Binding var reason: String
    let onConfirm: () -> Void
    @Environment(\.dismiss) private var dismiss

    var canConfirm: Bool { !requiresReason || !reason.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(DS.danger.opacity(0.12)).frame(width: 44, height: 44)
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(DS.danger)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(DS.textPrimary)
                    Text(message)
                        .font(.system(size: 13))
                        .foregroundStyle(DS.textSecondary)
                }
            }
            .padding(24)

            if requiresReason {
                Divider().foregroundStyle(DS.cardBorder)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Reason (required for audit log)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DS.textSecondary)
                    TextEditor(text: $reason)
                        .font(.system(size: 13))
                        .frame(height: 80)
                        .padding(8)
                        .background(DS.pageBg)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DS.cardBorder))
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
            }

            Divider().foregroundStyle(DS.cardBorder)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(.plain)
                    .foregroundStyle(DS.textSecondary)
                    .padding(.horizontal, 20).padding(.vertical, 9)
                    .background(DS.cardBg)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(DS.cardBorder))

                Button(confirmLabel) { onConfirm(); dismiss() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20).padding(.vertical, 9)
                    .background(canConfirm ? DS.danger : DS.danger.opacity(0.4))
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                    .disabled(!canConfirm)
            }
            .padding(24)
        }
        .frame(width: 460)
        .background(DS.cardBg)
    }
}
