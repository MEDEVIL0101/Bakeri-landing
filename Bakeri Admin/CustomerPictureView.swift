//
//  CustomerPictureView.swift
//  Bakeri Admin
//
//  Who our customers really are. Every vendor sorted into a customer type by
//  behaviour, the types compared trait by trait, every vendor scored against
//  the ICP, the written ICP, and customer interviews.
//

import SwiftUI

struct CustomerPictureView: View {
    var onNavigateToUser: (UUID) -> Void = { _ in }

    @AppStorage("crm.me") private var meRaw = CRMTeammate.harvey.rawValue
    @State private var profiles: [CustomerProfile] = []
    @State private var interviews: [AcqInterview] = []
    @State private var icpText = ""
    @State private var icpSavedAt: String?
    @State private var icpDirty = false
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var segmentFilter: CustomerSegment?
    @State private var sort: FitSort = .fit
    @State private var editingInterview: AcqInterview?
    @State private var addingInterview = false

    enum FitSort: String, CaseIterable { case fit = "ICP fit", value = "Order value", checkout = "Checkout share", recent = "Last order" }

    private var me: CRMTeammate { CRMTeammate(rawValue: meRaw) ?? .harvey }
    private var stats: [SegmentStats] { SegmentStats.all(profiles) }
    private var icpStats: SegmentStats? { stats.first { $0.segment == .creatorSeller } }

    var body: some View {
        ZStack {
            DS.pageBg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    if let errorText {
                        Text(errorText).font(.system(size: 12)).foregroundStyle(DS.danger).cardStyle()
                    }
                    if profiles.isEmpty && isLoading {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 300)
                    } else {
                        HStack(alignment: .top, spacing: 16) {
                            icpCard.frame(maxWidth: .infinity)
                            benchmarkCard.frame(width: 380)
                        }
                        segmentGrid
                        comparisonCard
                        vendorTable
                        interviewsCard
                    }
                }
                .padding(28)
            }
        }
        .task { await load() }
        .sheet(item: $editingInterview) { iv in
            InterviewSheet(interview: iv, me: me) { saved in replaceInterview(saved) }
        }
        .sheet(isPresented: $addingInterview) {
            InterviewSheet(interview: nil, me: me) { saved in interviews.insert(saved, at: 0) }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Customer Picture").font(DS.display(30)).tracking(-0.7).foregroundStyle(DS.textPrimary)
                Text("Every vendor sorted by how they actually use Bakerï, compared, and scored against the customer we want more of.")
                    .font(.system(size: 12)).foregroundStyle(DS.textSecondary)
            }
            Spacer()
            Button { Task { await load() } } label: {
                if isLoading { ProgressView().scaleEffect(0.5).frame(width: 14, height: 14) }
                else { Label("Refresh", systemImage: "arrow.clockwise") }
            }
        }
    }

    // MARK: - Written ICP

    private var icpCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(text: "Our ideal customer (ICP)")
                Spacer()
                if let icpSavedAt {
                    Text("Saved \(CRMDate.relative(CRMDate.parse(icpSavedAt)))").font(.system(size: 10)).foregroundStyle(DS.textTertiary)
                }
                Button("Save") { Task { await saveICP() } }
                    .buttonStyle(.ink).disabled(!icpDirty)
            }
            ZStack(alignment: .topLeading) {
                if icpText.isEmpty {
                    Text(Self.icpTemplate).font(.system(size: 12)).foregroundStyle(DS.textTertiary)
                        .padding(.horizontal, 9).padding(.vertical, 8).allowsHitTesting(false)
                }
                TextEditor(text: $icpText)
                    .font(.system(size: 12.5))
                    .scrollContentBackground(.hidden)
                    .padding(4)
                    .onChange(of: icpText) { icpDirty = true }
            }
            .frame(minHeight: 230)
            .background(DS.pageBg, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DS.cardBorder))
            Text("Write it from the interviews and the numbers on the right. Rewrite it whenever you learn something.")
                .font(.system(size: 10)).foregroundStyle(DS.textTertiary)
        }
        .cardStyle()
    }

    static let icpTemplate = """
    Who they are: …
    What they sell, and how (drops, pre-orders, custom, digital): …
    Where they sell today (Instagram, TikTok, markets): …
    How big (followers, orders a month, typical order): …
    The moment they need us: …
    Where to find them: …
    Not a fit: …
    """

    /// Live traits of the creator sellers: the measured version of the ICP.
    private var benchmarkCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "What the ICP looks like in the data")
            if let s = icpStats, s.count > 0 {
                Text("\(s.count) creator seller\(s.count == 1 ? "" : "s"): \(s.members.prefix(3).map(\.displayName).joined(separator: ", "))")
                    .font(.system(size: 11)).foregroundStyle(DS.textSecondary)
                benchRow("Paid through checkout", Intel.pct(s.checkoutShare), vs: stats.filter { $0.segment != .creatorSeller }, \.checkoutShare, pct: true)
                benchRow("Visits from social", Intel.pct(s.socialShare), vs: stats.filter { $0.segment != .creatorSeller }, \.socialShare, pct: true)
                benchRow("Average order", Intel.money(s.avgOrder), vs: stats.filter { $0.segment != .creatorSeller }, \.avgOrder, pct: false)
                benchRow("Stripe connected", Intel.pct(s.stripeShare), vs: stats.filter { $0.segment != .creatorSeller }, \.stripeShare, pct: true)
                benchRow("Sell digital products", Intel.pct(s.digitalShare), vs: stats.filter { $0.segment != .creatorSeller }, \.digitalShare, pct: true)
                benchRow("Referred by a vendor", "\(s.referredCount) of \(s.count)", vs: [], \.avgFit, pct: false)
                Divider()
                Text("Top traffic source: \(topSource(s.members)). Look-alikes score high on ICP fit in the table below.")
                    .font(.system(size: 11)).foregroundStyle(DS.textSecondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("No creator sellers yet.").font(.system(size: 12)).foregroundStyle(DS.textTertiary)
            }
        }
        .cardStyle()
    }

    private func benchRow(_ label: String, _ value: String, vs others: [SegmentStats],
                          _ kp: KeyPath<SegmentStats, Double>, pct: Bool) -> some View {
        let restMembers = others.flatMap(\.members)
        let rest = SegmentStats(segment: .orderBook, members: restMembers)
        let restValue = rest[keyPath: kp]
        return HStack {
            Text(label).font(.system(size: 12)).foregroundStyle(DS.textSecondary)
            Spacer()
            Text(value).font(.system(size: 13, weight: .bold)).monospacedDigit().foregroundStyle(DS.textPrimary)
            if !others.isEmpty {
                Text("others \(pct ? Intel.pct(restValue) : Intel.money(restValue))")
                    .font(.system(size: 10)).monospacedDigit().foregroundStyle(DS.textTertiary)
                    .frame(width: 92, alignment: .trailing)
            } else {
                Color.clear.frame(width: 92, height: 1)
            }
        }
    }

    private func topSource(_ members: [CustomerProfile]) -> String {
        let ig = members.map(\.v_instagram).reduce(0, +), tt = members.map(\.v_tiktok).reduce(0, +)
        let fb = members.map(\.v_facebook).reduce(0, +), dr = members.map(\.v_direct).reduce(0, +)
        return [("Instagram", ig), ("TikTok", tt), ("Facebook", fb), ("direct links", dr)].max { $0.1 < $1.1 }.map { $0.1 > 0 ? $0.0 : "—" } ?? "—"
    }

    // MARK: - Customer types

    private var segmentGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel(text: "Customer types")
                Spacer()
                Text("Sorted by behaviour: how they get paid, what they sell, how often. Click a type to filter the table.")
                    .font(.system(size: 10)).foregroundStyle(DS.textTertiary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14)], spacing: 14) {
                ForEach(stats) { s in segmentCard(s) }
            }
        }
    }

    private func segmentCard(_ s: SegmentStats) -> some View {
        let selected = segmentFilter == s.segment
        return Button { segmentFilter = selected ? nil : s.segment } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: s.segment.icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 30, height: 30).background(s.segment.color, in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text(s.segment.label).font(.system(size: 14, weight: .bold)).foregroundStyle(DS.textPrimary)
                        Text(s.segment.verdict.label).font(.system(size: 10, weight: .semibold)).foregroundStyle(s.segment.verdict.color)
                    }
                    Spacer()
                    Text("\(s.count)").font(DS.display(26)).monospacedDigit().foregroundStyle(DS.textPrimary)
                }
                Text(s.segment.summary).font(.system(size: 11)).foregroundStyle(DS.textSecondary)
                    .fixedSize(horizontal: false, vertical: true).lineLimit(3)
                HStack(spacing: 14) {
                    mini("Order value", Intel.money(s.value))
                    mini("Through checkout", Intel.pct(s.checkoutShare))
                    mini("Avg order", Intel.money(s.avgOrder))
                }
                if !s.members.isEmpty {
                    Text(s.members.prefix(3).map(\.displayName).joined(separator: " · ") + (s.count > 3 ? " +\(s.count - 3)" : ""))
                        .font(.system(size: 10)).foregroundStyle(DS.textTertiary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle(padding: 16)
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(selected ? DS.ink : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
    }

    private func mini(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.system(size: 13, weight: .bold)).monospacedDigit().foregroundStyle(DS.textPrimary)
            Text(label).font(.system(size: 9)).foregroundStyle(DS.textTertiary)
        }
    }

    // MARK: - Trait comparison

    private var comparisonCard: some View {
        let cols = stats.filter { $0.count > 0 }
        let rows: [(String, (SegmentStats) -> String)] = [
            ("Vendors", { "\($0.count)" }),
            ("Order value (all time)", { Intel.money($0.value) }),
            ("Order value (90 days)", { Intel.money($0.value90) }),
            ("Paid through checkout", { Intel.pct($0.checkoutShare) }),
            ("Average order", { Intel.money($0.avgOrder) }),
            ("Months selling (avg)", { String(format: "%.1f", $0.avgActiveMonths) }),
            ("Repeat buyers", { "\($0.repeatBuyers)" }),
            ("Storefront visits", { "\($0.visits)" }),
            ("Visits from social", { Intel.pct($0.socialShare) }),
            ("Stripe connected", { Intel.pct($0.stripeShare) }),
            ("Sell digital", { Intel.pct($0.digitalShare) }),
            ("Do custom work", { Intel.pct($0.customShare) }),
            ("Referred by a vendor", { "\($0.referredCount)" }),
            ("Average ICP fit", { String(format: "%.0f", $0.avgFit) }),
        ]
        return VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "Types side by side")
            ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow {
                        Text("").frame(width: 170, alignment: .leading)
                        ForEach(cols) { c in
                            HStack(spacing: 5) {
                                Circle().fill(c.segment.color).frame(width: 7, height: 7)
                                Text(c.segment.label).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                            }
                            .frame(width: 150, alignment: .leading).padding(.vertical, 6)
                        }
                    }
                    ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                        GridRow {
                            Text(row.0).font(.system(size: 11.5)).foregroundStyle(DS.textSecondary)
                                .frame(width: 170, alignment: .leading)
                            ForEach(cols) { c in
                                Text(row.1(c)).font(.system(size: 12, weight: c.segment == .creatorSeller ? .bold : .regular))
                                    .monospacedDigit().foregroundStyle(DS.textPrimary)
                                    .frame(width: 150, alignment: .leading)
                            }
                        }
                        .padding(.vertical, 5)
                        .background(i % 2 == 0 ? DS.chip.opacity(0.5) : .clear)
                    }
                }
            }
        }
        .cardStyle()
    }

    // MARK: - Vendor table

    private var tableRows: [CustomerProfile] {
        let base = segmentFilter.map { seg in profiles.filter { $0.segment == seg } } ?? profiles
        switch sort {
        case .fit:      return base.sorted { $0.icpFit.score > $1.icpFit.score }
        case .value:    return base.sorted { $0.value_total > $1.value_total }
        case .checkout: return base.sorted { $0.checkoutShare > $1.checkoutShare }
        case .recent:   return base.sorted { ($0.lastOrder ?? .distantPast) > ($1.lastOrder ?? .distantPast) }
        }
    }

    private var vendorTable: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(text: segmentFilter.map { "\($0.label) · ICP fit" } ?? "Every vendor · ICP fit")
                if segmentFilter != nil {
                    Button("Show all") { segmentFilter = nil }.buttonStyle(.link).font(.system(size: 11))
                }
                Spacer()
                Picker("Sort", selection: $sort) {
                    ForEach(FitSort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .frame(width: 180)
            }
            HStack(spacing: 0) {
                head("Vendor", 220); head("Type", 150); head("ICP fit", 70); head("Order value", 90)
                head("Checkout", 70); head("Avg order", 80); head("Top source", 80); head("Why", nil)
            }
            Divider()
            ForEach(tableRows) { p in
                let fit = p.icpFit
                Button { onNavigateToUser(p.id) } label: {
                    HStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(p.displayName).font(.system(size: 12, weight: .semibold)).foregroundStyle(DS.textPrimary).lineLimit(1)
                            Text(p.location ?? "—").font(.system(size: 10)).foregroundStyle(DS.textTertiary).lineLimit(1)
                        }
                        .frame(width: 220, alignment: .leading)
                        HStack(spacing: 5) {
                            Circle().fill(p.segment.color).frame(width: 7, height: 7)
                            Text(p.segment.label).font(.system(size: 11)).foregroundStyle(DS.textSecondary).lineLimit(1)
                        }
                        .frame(width: 150, alignment: .leading)
                        fitBadge(fit.score).frame(width: 70, alignment: .leading)
                        cell(Intel.money(p.value_total), 90)
                        cell(p.value_total > 0 ? Intel.pct(p.checkoutShare) : "—", 70)
                        cell(p.orders_total > 0 ? Intel.money(p.avgOrder) : "—", 80)
                        cell(p.topSource, 80)
                        Text(fit.reasons.prefix(3).joined(separator: " · "))
                            .font(.system(size: 10.5)).foregroundStyle(DS.textSecondary).lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(fit.reasons.joined(separator: "\n"))
                Rectangle().fill(DS.cardBorder.opacity(0.6)).frame(height: 0.5)
            }
        }
        .cardStyle()
    }

    private func head(_ t: String, _ w: CGFloat?) -> some View {
        Text(t.uppercased()).font(.system(size: 9, weight: .bold)).tracking(0.6).foregroundStyle(DS.textTertiary)
            .frame(width: w, alignment: .leading)
            .frame(maxWidth: w == nil ? .infinity : nil, alignment: .leading)
    }

    private func cell(_ t: String, _ w: CGFloat) -> some View {
        Text(t).font(.system(size: 12)).monospacedDigit().foregroundStyle(DS.textPrimary).frame(width: w, alignment: .leading)
    }

    private func fitBadge(_ score: Int) -> some View {
        let color = score >= 60 ? DS.success : score >= 35 ? DS.gold : DS.textTertiary
        return Text("\(score)").font(.system(size: 11, weight: .bold)).monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
    }

    // MARK: - Interviews

    private var interviewsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel(text: "Customer interviews")
                Text("\(interviews.count)").font(.system(size: 10, weight: .bold)).foregroundStyle(DS.textTertiary)
                Spacer()
                Button { addingInterview = true } label: { Label("Log interview", systemImage: "plus") }
                    .buttonStyle(.ink)
            }
            if interviews.isEmpty {
                Text("Start with Steph and Karissa: how they found Bakerï, what they used before, who they follow and learn from, who else sells like them. The roadmap's Learn phase has the list.")
                    .font(.system(size: 12)).foregroundStyle(DS.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 360), spacing: 14)], spacing: 14) {
                ForEach(interviews) { iv in
                    Button { editingInterview = iv } label: { interviewTile(iv) }.buttonStyle(.plain)
                }
            }
            if !interviews.isEmpty { patternsRow }
        }
        .cardStyle()
    }

    private func interviewTile(_ iv: AcqInterview) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(iv.person).font(.system(size: 13, weight: .bold)).foregroundStyle(DS.textPrimary)
                if let b = iv.business, !b.isEmpty { Text(b).font(.system(size: 11)).foregroundStyle(DS.textSecondary) }
                Spacer()
                Text(iv.held_on).font(.system(size: 10)).foregroundStyle(DS.textTertiary)
            }
            ForEach(["found_us", "pains", "hangouts"], id: \.self) { key in
                if let v = iv.value(key), !v.isEmpty,
                   let label = AcqInterview.fields.first(where: { $0.key == key })?.label {
                    (Text(label + ": ").font(.system(size: 11, weight: .semibold)) + Text(v).font(.system(size: 11)))
                        .foregroundStyle(DS.textSecondary).lineLimit(2)
                }
            }
            if let q = iv.quotes, !q.isEmpty {
                Text("“\(q)”").font(.system(size: 11)).italic().foregroundStyle(DS.berry).lineLimit(2)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.pageBg, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(DS.cardBorder))
    }

    /// Words that keep coming up across interviews, per question.
    private var patternsRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: "Coming up again and again")
            ForEach(["found_us", "hangouts", "before_tools", "pains"], id: \.self) { key in
                let words = Self.recurring(interviews.compactMap { $0.value(key) })
                if !words.isEmpty, let label = AcqInterview.fields.first(where: { $0.key == key })?.label {
                    HStack(spacing: 6) {
                        Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(DS.textSecondary).frame(width: 140, alignment: .leading)
                        ForEach(words.prefix(6), id: \.0) { w in
                            Text("\(w.0) ×\(w.1)").font(.system(size: 10, weight: .medium))
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(DS.chip, in: Capsule()).foregroundStyle(DS.textPrimary)
                        }
                    }
                }
            }
        }
        .padding(.top, 4)
    }

    static func recurring(_ texts: [String]) -> [(String, Int)] {
        let stop: Set<String> = ["the", "and", "for", "with", "that", "this", "they", "she", "her", "was", "but", "from",
                                 "what", "have", "had", "their", "them", "who", "not", "you", "are", "about", "just", "she's"]
        var counts: [String: Int] = [:]
        for t in texts {
            let words = Set(t.lowercased().components(separatedBy: CharacterSet.letters.union(.init(charactersIn: "#@")).inverted)
                .filter { $0.count >= 3 && !stop.contains($0) })
            for w in words { counts[w, default: 0] += 1 }
        }
        return counts.filter { $0.value >= 2 }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map { ($0.key, $0.value) }
    }

    // MARK: - Load / save

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        let service = SupabaseAdminService.shared
        do {
            async let p = service.fetchCustomerProfiles()
            async let i: [AcqInterview] = service.acqFetch("acq_interviews", order: "held_on.desc,created_at.desc")
            async let n: [AcqNote] = service.acqFetch("acq_notes", order: "key")
            profiles = try await p
            interviews = try await i
            if let icp = try await n.first(where: { $0.key == "icp" }) {
                icpText = icp.body
                icpSavedAt = icp.body.isEmpty ? nil : icp.updated_at
            }
            icpDirty = false
            errorText = nil
        } catch {
            errorText = "Couldn't load: \(error.localizedDescription)"
        }
    }

    private func saveICP() async {
        do {
            let n: AcqNote = try await SupabaseAdminService.shared.acqUpdate(
                "acq_notes", match: "icp", key: "key", ["body": icpText, "updated_by": me.rawValue])
            icpSavedAt = n.updated_at
            icpDirty = false
        } catch {
            errorText = "Couldn't save the ICP: \(error.localizedDescription)"
        }
    }

    private func replaceInterview(_ iv: AcqInterview) {
        if let i = interviews.firstIndex(where: { $0.id == iv.id }) { interviews[i] = iv }
    }
}

// MARK: - Interview sheet

private struct InterviewSheet: View {
    let interview: AcqInterview?
    let me: CRMTeammate
    let onSaved: (AcqInterview) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var person = ""
    @State private var business = ""
    @State private var heldOn = Date()
    @State private var answers: [String: String] = [:]
    @State private var isSaving = false
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(interview == nil ? "Log an interview" : "Interview with \(interview!.person)")
                .font(DS.display(22)).tracking(-0.4)
            HStack(spacing: 10) {
                TextField("Person", text: $person).textFieldStyle(.roundedBorder)
                TextField("Business", text: $business).textFieldStyle(.roundedBorder)
                DatePicker("", selection: $heldOn, displayedComponents: .date).labelsHidden().frame(width: 120)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(AcqInterview.fields, id: \.key) { f in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(f.label).font(.system(size: 12, weight: .semibold))
                            if !f.prompt.isEmpty {
                                Text(f.prompt).font(.system(size: 10)).foregroundStyle(DS.textTertiary)
                            }
                            TextEditor(text: Binding(get: { answers[f.key] ?? "" }, set: { answers[f.key] = $0 }))
                                .font(.system(size: 12)).frame(height: 54).padding(3)
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(DS.cardBorder))
                        }
                    }
                }
            }
            if let errorText { Text(errorText).font(.system(size: 11)).foregroundStyle(DS.danger) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(.outline)
                Button("Save") { Task { await save() } }
                    .keyboardShortcut(.defaultAction).buttonStyle(.ink)
                    .disabled(person.trimmingCharacters(in: .whitespaces).isEmpty || isSaving)
            }
        }
        .padding(24)
        .frame(width: 640, height: 700)
        .background(DS.pageBg)
        .onAppear {
            guard let iv = interview else { return }
            person = iv.person
            business = iv.business ?? ""
            heldOn = CRMDate.day.date(from: iv.held_on) ?? Date()
            for f in AcqInterview.fields { answers[f.key] = iv.value(f.key) ?? "" }
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        var fields: [String: Any] = [
            "person": person.trimmingCharacters(in: .whitespaces),
            "business": business.isEmpty ? NSNull() : business,
            "held_on": CRMDate.day.string(from: heldOn),
            "author": me.rawValue,
        ]
        for f in AcqInterview.fields {
            let v = (answers[f.key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            fields[f.key] = v.isEmpty ? NSNull() : v
        }
        do {
            let service = SupabaseAdminService.shared
            let saved: AcqInterview = try await (interview == nil
                ? service.acqInsert("acq_interviews", fields)
                : service.acqUpdate("acq_interviews", match: interview!.id.uuidString, fields))
            onSaved(saved)
            dismiss()
        } catch {
            errorText = "Couldn't save: \(error.localizedDescription)"
        }
    }
}
