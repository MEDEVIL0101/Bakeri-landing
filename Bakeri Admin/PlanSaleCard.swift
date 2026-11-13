import SwiftUI

/// A site-wide plan sale (plan_sales, e.g. Black Friday: 50% off the first 3
/// monthly payments). On = the homepage hero, plan pages and checkout all apply it.
struct PlanSale: Decodable, Identifiable {
    let id: String
    let label: String
    let percent_off: Int
    let months: Int
    let active: Bool
    let ends_at: String?

    var endsDate: Date? {
        guard let ends_at else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: ends_at) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: ends_at)
    }
}

struct PlanSaleCard: View {
    @State private var sales: [PlanSale] = []
    @State private var busy: String?
    @State private var error: String?

    var body: some View {
        if !sales.isEmpty || error != nil {
            VStack(alignment: .leading, spacing: 12) {
                Text("Plan sale").font(.system(size: 15, weight: .semibold)).foregroundStyle(DS.textPrimary)
                ForEach(sales) { sale in
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(sale.label): \(sale.percent_off)% off the first \(sale.months) months")
                                .font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.textPrimary)
                            Text(status(sale)).font(.system(size: 12)).foregroundStyle(DS.textSecondary)
                        }
                        Spacer()
                        if busy == sale.id { ProgressView().controlSize(.small) }
                        Toggle("", isOn: Binding(get: { sale.active }, set: { on in Task { await set(sale, on) } }))
                            .toggleStyle(.switch).labelsHidden().disabled(busy != nil)
                    }
                }
                if let error { Text(error).font(.system(size: 12)).foregroundStyle(DS.danger) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle(padding: 16)
        } else {
            Color.clear.frame(height: 0).task { await load() }
        }
    }

    private func status(_ sale: PlanSale) -> String {
        let ends = sale.endsDate.map { d -> String in
            let f = DateFormatter(); f.dateFormat = "MMM d"; f.timeZone = TimeZone(identifier: "America/Toronto")
            return f.string(from: d.addingTimeInterval(-1))
        }
        if let d = sale.endsDate, d < Date() { return "Ended \(ends ?? "")" }
        return sale.active
            ? "Live on the homepage, plan pages and checkout\(ends.map { " until the end of \($0)" } ?? "")"
            : "Off\(ends.map { " · runs until the end of \($0) once switched on" } ?? "")"
    }

    private func load() async {
        do { sales = try await SupabaseAdminService.shared.fetchPlanSales(); error = nil }
        catch { self.error = "Couldn’t load the plan sale: \(error.localizedDescription)" }
    }

    private func set(_ sale: PlanSale, _ on: Bool) async {
        busy = sale.id
        defer { busy = nil }
        do { try await SupabaseAdminService.shared.setPlanSaleActive(id: sale.id, active: on); await load() }
        catch { self.error = "Couldn’t switch the sale \(on ? "on" : "off"): \(error.localizedDescription)" }
    }
}
