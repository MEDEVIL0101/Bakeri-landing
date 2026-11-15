//
//  PlatformRevenueCard.swift
//  Bakeri Admin
//
//  Bakerï's ACTUAL revenue for the selected range — application fees on
//  storefront payments + plan subscriptions, read from Stripe via the
//  admin-platform-revenue edge function. Shared by Command Centre + Analytics.
//

import SwiftUI
import Charts

struct PlatformRevenueCard: View {
    let revenue: PlatformRevenue?
    let isLoading: Bool
    let error: String?
    let rangePhrase: String
    /// The range shown, for drill-downs into the Stripe payments behind each figure.
    var from: Date? = nil
    var to: Date? = nil

    private struct Bar: Identifiable {
        let id = UUID()
        let date: Date
        let source: String
        let amount: Double
    }

    private var bars: [Bar] {
        guard let revenue else { return [] }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        return revenue.daily.flatMap { d -> [Bar] in
            guard let date = f.date(from: d.day) else { return [] }
            return [Bar(date: date, source: "Payment fees", amount: d.fees),
                    Bar(date: date, source: "Subscriptions", amount: d.subscriptions)]
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                SectionLabel(text: "Bakerï Revenue — \(rangePhrase.capitalized)")
                if isLoading { ProgressView().scaleEffect(0.5).frame(width: 12, height: 12) }
                Spacer()
                Text("Actual, from Stripe\(revenue.map { " · \($0.currency.uppercased())" } ?? "")")
                    .font(.system(size: 11)).foregroundStyle(DS.textTertiary)
            }

            if let error, revenue == nil {
                Text("Couldn't load revenue from Stripe: \(error)")
                    .font(.system(size: 12)).foregroundStyle(DS.danger)
                    .cardStyle()
            } else {
                let t = revenue?.totals
                HStack(spacing: 14) {
                    tile("Revenue", value: t?.revenue, detail: "revenue", sub: "fees + subscriptions, after refunds", color: DS.gold)
                    tile("Payment Fees", value: t?.netFees, detail: "fees",
                         sub: (t?.application_fee_refunds ?? 0) < 0 ? "\(fmt(abs(t!.application_fee_refunds))) refunded" : "on storefront payments",
                         color: DS.brand)
                    tile("Subscriptions", value: t?.netSubscriptions, detail: "subscriptions",
                         sub: (t?.subscription_refunds ?? 0) < 0 ? "\(fmt(abs(t!.subscription_refunds))) refunded" : "plan payments",
                         color: DS.info)
                    tile("Stripe Costs", value: t.map { -($0.stripe_costs + $0.referral_payouts) }, detail: "all_costs",
                         sub: (t?.referral_payouts ?? 0) > 0 ? "incl. \(fmt(t!.referral_payouts)) referral payouts" : "Connect, Radar, payout fees",
                         color: DS.danger)
                    tile("Net", value: t?.net, detail: "net", sub: "what Bakerï keeps", color: DS.success)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Daily revenue").font(.system(size: 12, weight: .semibold)).foregroundStyle(DS.textSecondary)
                    if bars.isEmpty {
                        Text(isLoading ? "Loading…" : "No revenue in this range")
                            .font(.system(size: 12)).foregroundStyle(DS.textTertiary)
                            .frame(maxWidth: .infinity, minHeight: 120)
                    } else {
                        Chart(bars) { b in
                            BarMark(x: .value("Date", b.date, unit: .day), y: .value("Amount", b.amount))
                                .foregroundStyle(by: .value("Source", b.source))
                                .cornerRadius(2)
                        }
                        .chartForegroundStyleScale(["Payment fees": DS.brand, "Subscriptions": DS.info])
                        .chartDrill(Date.self) { d in
                            let day = drillDay(d)
                            return .revenue("Bakerï revenue, \(drillDayTitle(d))", "revenue", from: day.from, to: day.to)
                        }
                        .chartYAxis {
                            AxisMarks(position: .leading) { v in
                                AxisGridLine().foregroundStyle(DS.cardBorder.opacity(0.5))
                                AxisValueLabel {
                                    if let d = v.as(Double.self) {
                                        Text("$\(Int(d))").font(.system(size: 10)).foregroundStyle(DS.textTertiary)
                                    }
                                }
                            }
                        }
                        .chartXAxis {
                            AxisMarks { _ in
                                AxisGridLine().foregroundStyle(DS.cardBorder.opacity(0.5))
                                AxisValueLabel(format: .dateTime.month().day())
                                    .font(.system(size: 10)).foregroundStyle(DS.textTertiary)
                            }
                        }
                        .frame(height: 180)
                    }
                }
                .cardStyle()
            }
        }
    }

    private func tile(_ label: String, value: Double?, detail: String, sub: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label.uppercased())
                .font(.system(size: 9, weight: .bold)).tracking(0.8).foregroundStyle(DS.textTertiary)
            Text(value.map(fmt) ?? "—")
                .font(.system(size: 22, weight: .bold, design: .default)).foregroundStyle(DS.textPrimary)
            Text(sub).font(.system(size: 11)).foregroundStyle(DS.textSecondary).lineLimit(1)
            Rectangle().fill(color).frame(height: 3).clipShape(Capsule())
        }
        .cardStyle()
        .frame(maxWidth: .infinity)
        .drill(value == nil ? nil : .revenue("\(label) — \(rangePhrase)", detail, from: from, to: to,
                                             note: "Each Stripe transaction behind this figure."))
    }

    private func fmt(_ v: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = (revenue?.currency ?? "cad").uppercased()
        f.maximumFractionDigits = 2
        return f.string(from: NSNumber(value: v)) ?? "$0"
    }
}
