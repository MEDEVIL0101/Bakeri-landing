//
//  SidebarView.swift
//  Bakeri Admin
//
//  Bakeri Classic sidebar: parchment panel, BAKERÏ wordmark, black pill on selection.
//

import SwiftUI

struct SidebarView: View {
    @Binding var selection: SidebarItem?
    let stats: BakeriDashboardStats
    /// Called on every click, including the screen already open, so it can go back to its top level.
    var onSelect: (SidebarItem) -> Void = { _ in }

    var body: some View {
        VStack(spacing: 0) {
            logoHeader
            Rectangle().fill(DS.sidebarBorder).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    navSection("Overview") {
                        navItem(.dashboard, icon: "square.grid.2x2",              label: "Command Centre")
                        navItem(.analytics, icon: "chart.line.uptrend.xyaxis",    label: "Analytics")
                        navItem(.intelligence, icon: "brain.head.profile",        label: "Intelligence")
                        navItem(.usage,     icon: "square.stack.3d.up",           label: "Usage")
                        navItem(.website,   icon: "globe",                        label: "Website")
                    }
                    navSection("Users") {
                        navItem(.users, icon: "person.2",                         label: "All Users",
                                badge: stats.totalUsers, badgeColor: DS.textSecondary)
                        navItem(.userMap, icon: "map",                            label: "User Map")
                        navItem(.acquisition, icon: "flag.checkered",             label: "Acquisition")
                        navItem(.customers, icon: "person.3.sequence",            label: "Customer Picture")
                        navItem(.crm, icon: "person.crop.rectangle.stack",       label: "Pipeline")
                    }
                    // Growth Partners aren't users: their own section.
                    navSection("Growth Partners") {
                        navItem(.growthPartners, icon: "person.2.wave.2",        label: "Growth Partners")
                    }
                    navSection("Support") {
                        navItem(.support, icon: "bubble.left.and.bubble.right",   label: "Feedback Queue",
                                badge: stats.openTickets, badgeColor: DS.danger)
                    }
                    navSection("Marketplace") {
                        navItem(.readyNow,    icon: "bolt",                    label: "Ready Now")
                        navItem(.preOrders,   icon: "calendar.badge.clock",   label: "Pre-Orders")
                        navItem(.commissions, icon: "paintbrush.pointed",      label: "Custom Orders")
                        navItem(.orders,      icon: "bag.fill",                label: "All Orders")
                    }
                }
                .padding(.vertical, 6)
                .padding(.bottom, 12)
            }
            Spacer()
            footerBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DS.sidebarBg)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(DS.sidebarBorder)
                .frame(width: 1)
        }
    }

    // MARK: - Logo header

    private var logoHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image("Wordmark")
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(height: 22)
                .accessibilityLabel("Bakerï")
            HStack(spacing: 6) {
                Text("ADMIN")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1.6)
                    .foregroundStyle(DS.sidebarText)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 22)
        .padding(.bottom, 16)
    }

    // MARK: - Section wrapper

    @ViewBuilder
    private func navSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(DS.tan)
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 4)
            content()
        }
    }

    // MARK: - Nav item

    private func navItem(
        _ item: SidebarItem, icon: String, label: String,
        badge: Int = 0, badgeColor: Color = DS.warning
    ) -> some View {
        let isSelected = selection == item
        return Button { selection = item; onSelect(item) } label: {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isSelected ? .white : DS.sidebarText)
                    .frame(width: 16)
                Text(label)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .white : DS.sidebarTextHi.opacity(0.82))
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                if badge > 0 {
                    Text("\(badge)")
                        .font(.system(size: 9, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? DS.ink : badgeColor)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(isSelected ? Color.white : badgeColor.opacity(0.14))
                        .clipShape(Capsule())
                }
            }
            .padding(.vertical, 7)
            .padding(.horizontal, 10)
            .background {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isSelected ? DS.ink : Color.clear)
                    .shadow(color: DS.ink.opacity(isSelected ? 0.18 : 0), radius: 4, y: 2)
            }
            .padding(.horizontal, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.15), value: isSelected)
    }

    // MARK: - Footer

    private var footerBar: some View {
        VStack(spacing: 0) {
            Rectangle().fill(DS.sidebarBorder).frame(height: 1)
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(DS.ink)
                        .frame(width: 28, height: 28)
                    Text("B")
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Administrator")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DS.sidebarTextHi)
                        .lineLimit(1)
                    Text("Service Role")
                        .font(.system(size: 10))
                        .foregroundStyle(DS.sidebarText)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                HStack(spacing: 3) {
                    Circle().fill(DS.success).frame(width: 5, height: 5)
                    Text("Live")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(DS.success)
                }
                .fixedSize()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
    }
}
