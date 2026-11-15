//
//  AcquisitionView.swift
//  Bakeri Admin
//
//  The customer-acquisition plan and its scoreboard: this week's numbers,
//  the funnel from outreach to first checkout sale, the roadmap
//  (Learn → Find → Reach → Convert → Measure) shared by Harvey and Diana,
//  and the experiment log, so channels are judged on evidence.
//

import SwiftUI
import Charts

struct AcquisitionView: View {
    var onOpenPipeline: () -> Void = {}
    var onOpenCustomers: () -> Void = {}

    @AppStorage("crm.me") private var meRaw = CRMTeammate.harvey.rawValue
    @State private var weeks: [AcqWeek] = []
    @State private var roadmap: [RoadmapItem] = []
    @State private var experiments: [AcqExperiment] = []
    @State private var profiles: [CustomerProfile] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var window = 4
    @State private var editingItem: RoadmapItem?
    @State private var addingItemPhase: AcqPhase?
    @State private var editingExperiment: AcqExperiment?
    @State private var addingExperiment = false
    @State private var hideDone = false

    private var me: CRMTeammate { CRMTeammate(rawValue: meRaw) ?? .harvey }
    private var recent: [AcqWeek] { Array(weeks.suffix(window)) }
    private func total(_ step: AcqFunnelStep) -> Int { recent.map { step.value($0) }.reduce(0, +) }

    // MARK: Drill-downs (Drill.swift)

    /// Server weeks start Monday 00:00 UTC.
    private func weekStart(_ w: AcqWeek) -> Date { ISO8601DateFormatter().date(from: "\(w.week)T00:00:00Z") ?? (w.date ?? Date()) }
    private var windowPhrase: String { window == 1 ? "this week" : "last \(window) weeks" }
    /// The rows behind a funnel step over the window: one query per week, so
    /// the rows add up to the weekly counts exactly.
    private func drill(_ step: AcqFunnelStep, note: String? = nil) -> DrillTarget {
        DrillTarget(title: "\(step.label) — \(windowPhrase)", note: note,
                    source: .queries(recent.map { w in
                        let s = weekStart(w); return step.drill(from: s, to: s.addingTimeInterval(7 * 86_400)) }),
                    noun: ["creators_added", "contacted", "replied"].contains(step.rawValue) ? ("prospect", "prospects")
                        : step == .site_visitors || step == .plan_views ? ("visitor", "visitors") : ("person", "people"))
    }
    private var abandonedDrill: DrillTarget {
        DrillTarget(title: "Abandoned sign-ups — \(windowPhrase)", note: "Started signing up but never completed it. Not users.",
                    source: .queries(recent.map { w in
                        let s = weekStart(w); return ("users", s, s.addingTimeInterval(7 * 86_400), "abandoned") }),
                    noun: ("person", "people"))
    }

    var body: some View {
        ZStack {
            DS.pageBg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    if let errorText {
                        Text(errorText).font(.system(size: 12)).foregroundStyle(DS.danger).cardStyle()
                    }
                    if weeks.isEmpty && isLoading {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 300)
                    } else {
                        kpis
                        HStack(alignment: .top, spacing: 16) {
                            funnelCard.frame(maxWidth: .infinity)
                            trendCard.frame(width: 420)
                        }
                        roadmapCard
                        experimentsCard
                        weeklyTable
                    }
                }
                .padding(28)
            }
        }
        .task { await load() }
        .sheet(item: $editingItem) { item in
            RoadmapItemSheet(item: item, phase: item.acqPhase) { saved in replaceItem(saved) } onDelete: {
                roadmap.removeAll { $0.id == item.id }
            }
        }
        .sheet(item: $addingItemPhase) { phase in
            RoadmapItemSheet(item: nil, phase: phase) { saved in roadmap.append(saved) } onDelete: {}
        }
        .sheet(item: $editingExperiment) { ex in
            ExperimentSheet(experiment: ex, me: me) { saved in replaceExperiment(saved) }
        }
        .sheet(isPresented: $addingExperiment) {
            ExperimentSheet(experiment: nil, me: me) { saved in experiments.insert(saved, at: 0) }
        }
    }

    // MARK: - Header + KPIs

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Acquisition").font(DS.display(30)).tracking(-0.7).foregroundStyle(DS.textPrimary)
                Text("Finding more customers like Cookies by Steph: the plan, the numbers and what we're testing.")
                    .font(.system(size: 12)).foregroundStyle(DS.textSecondary)
            }
            Spacer()
            Picker("", selection: $window) {
                Text("This week").tag(1)
                Text("4 weeks").tag(4)
                Text("12 weeks").tag(12)
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 250)
            Button { onOpenPipeline() } label: { Label("Pipeline", systemImage: "person.crop.rectangle.stack") }
            Button { Task { await load() } } label: {
                if isLoading { ProgressView().scaleEffect(0.5).frame(width: 14, height: 14) }
                else { Label("Refresh", systemImage: "arrow.clockwise") }
            }
        }
    }

    private var kpis: some View {
        let icp = profiles.filter { $0.segment == .creatorSeller }
        let lookalikes = profiles.filter { $0.segment != .creatorSeller && $0.icpFit.score >= 50 }
        let done = roadmap.filter(\.isDone).count
        return HStack(spacing: 14) {
            kpi("Creators emailed", "\(total(.contacted))", sub: "\(total(.creators_added)) added · \(total(.replied)) replied", accent: DS.pink,
                drill: drill(.contacted))
            kpi("Sign-ups", "\(total(.signups))",
                sub: "\(recent.map { $0.abandoned ?? 0 }.reduce(0, +)) abandoned sign-ups", accent: DS.brand,
                drill: drill(.signups, note: "Completed sign-ups: their plan started."))
            kpi("Paying + first checkout sale", "\(total(.paid)) · \(total(.first_checkout_sales))",
                sub: "first payment · first sale through checkout", accent: DS.success,
                drill: DrillTarget(title: "Paying + first checkout sale — \(windowPhrase)", note: "First plan payments, then first checkout sales.",
                                   source: .queries(recent.flatMap { w -> [(metric: String, from: Date?, to: Date?, key: String?)] in
                                       let s = weekStart(w), e = s.addingTimeInterval(7 * 86_400)
                                       return [AcqFunnelStep.paid.drill(from: s, to: e), AcqFunnelStep.first_checkout_sales.drill(from: s, to: e)]
                                   }), noun: ("row", "rows")))
            kpi("ICP customers", "\(icp.count)", sub: "\(lookalikes.count) more look like them", accent: DS.berry,
                drill: .rows("ICP customers (creator sellers)", icp.map {
                    DrillRow(id: $0.id.uuidString, userId: $0.id, title: $0.displayName,
                             subtitle: "ICP fit \($0.icpFit.score) · \(Intel.money($0.value_total)) in orders", value: $0.value_total)
                } + lookalikes.map {
                    DrillRow(id: $0.id.uuidString, userId: $0.id, title: $0.displayName,
                             subtitle: "Look-alike · ICP fit \($0.icpFit.score) · \($0.segment.label)", value: $0.value_total)
                }, note: "Creator sellers first, then look-alikes (ICP fit 50+). Value = order value.", unit: .money, noun: ("vendor", "vendors")))
            kpi("Roadmap", "\(done) of \(roadmap.count)",
                sub: "\(roadmap.filter(\.isOverdue).count) overdue", accent: DS.gold,
                drill: .rows("Roadmap", roadmap.map {
                    DrillRow(id: $0.id.uuidString, title: $0.title,
                             subtitle: [$0.acqPhase.label, $0.isDone ? "done" : ($0.isOverdue ? "overdue" : "open")].joined(separator: " · "))
                }, noun: ("item", "items")))
        }
    }

    private func kpi(_ label: String, _ value: String, sub: String, accent: Color, drill: DrillTarget) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label.uppercased()).font(.system(size: 9, weight: .bold)).tracking(0.8).foregroundStyle(DS.textTertiary)
            Text(value).font(DS.display(24)).tracking(-0.4).monospacedDigit().foregroundStyle(DS.textPrimary)
            Text(sub).font(.system(size: 11)).foregroundStyle(DS.textSecondary).lineLimit(1)
            Rectangle().fill(accent).frame(height: 3).clipShape(Capsule())
        }
        .cardStyle()
        .frame(maxWidth: .infinity)
        .drill(drill)
    }

    // MARK: - Funnel

    private var funnelCard: some View {
        let steps = AcqFunnelStep.allCases
        let top = max(1, steps.map(total).max() ?? 1)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(text: "Funnel · \(window == 1 ? "this week" : "last \(window) weeks")")
                Spacer()
                Text("Judge a channel after a few hundred visitors, not a few days")
                    .font(.system(size: 10)).foregroundStyle(DS.textTertiary)
            }
            ForEach(Array(steps.enumerated()), id: \.element) { i, step in
                if i == 0 || steps[i - 1].group != step.group {
                    Text(step.group.uppercased()).font(.system(size: 9, weight: .bold)).tracking(0.8)
                        .foregroundStyle(DS.textTertiary).padding(.top, i == 0 ? 0 : 6)
                }
                let n = total(step)
                let prev = i > 0 && steps[i - 1].group == step.group ? total(steps[i - 1]) : nil
                HStack(spacing: 10) {
                    Text(step.label).font(.system(size: 12)).foregroundStyle(DS.textPrimary).frame(width: 190, alignment: .leading)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(DS.chip)
                            Capsule().fill(color(for: step.group))
                                .frame(width: n > 0 ? max(6, g.size.width * CGFloat(n) / CGFloat(top)) : 0)
                        }
                    }
                    .frame(height: 10)
                    Text("\(n)").font(.system(size: 12, weight: .bold)).monospacedDigit().frame(width: 40, alignment: .trailing)
                        .drill(drill(step))
                    Text(prev.map { $0 > 0 ? Intel.pct(Double(n) / Double($0)) : "—" } ?? "")
                        .font(.system(size: 10)).monospacedDigit().foregroundStyle(DS.textTertiary).frame(width: 44, alignment: .trailing)
                }
            }
        }
        .cardStyle()
    }

    private func color(for group: String) -> Color {
        switch group {
        case "Outreach": return DS.pink
        case "Website":  return DS.brand
        default:         return DS.success
        }
    }

    private var trendCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Weekly trend")
            Chart {
                ForEach(weeks) { w in
                    if let d = w.date {
                        LineMark(x: .value("Week", d, unit: .weekOfYear), y: .value("n", w.contacted))
                            .foregroundStyle(by: .value("Series", "Creators emailed"))
                        LineMark(x: .value("Week", d, unit: .weekOfYear), y: .value("n", w.signups))
                            .foregroundStyle(by: .value("Series", "Sign-ups"))
                        LineMark(x: .value("Week", d, unit: .weekOfYear), y: .value("n", w.paid + w.first_checkout_sales))
                            .foregroundStyle(by: .value("Series", "Paying / first sale"))
                    }
                }
            }
            .chartForegroundStyleScale(["Creators emailed": DS.pink, "Sign-ups": DS.brand, "Paying / first sale": DS.success])
            .chartDrill(Date.self) { d in
                guard let w = weeks.last(where: { weekStart($0) <= d.addingTimeInterval(86_400) }) else { return nil }
                let s = weekStart(w), e = s.addingTimeInterval(7 * 86_400)
                return DrillTarget(title: "Week of \(drillDayTitle(s))", note: "Creators emailed, sign-ups, then first payments and first sales.",
                                   source: .queries([AcqFunnelStep.contacted.drill(from: s, to: e), AcqFunnelStep.signups.drill(from: s, to: e),
                                                     AcqFunnelStep.paid.drill(from: s, to: e), AcqFunnelStep.first_checkout_sales.drill(from: s, to: e)]),
                                   noun: ("row", "rows"))
            }
            .chartLegend(position: .bottom)
            .frame(height: 230)
        }
        .cardStyle()
    }

    // MARK: - Roadmap

    private var roadmapCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel(text: "Roadmap")
                let done = roadmap.filter(\.isDone).count
                Text("\(done) of \(roadmap.count) done").font(.system(size: 10)).foregroundStyle(DS.textTertiary)
                Spacer()
                Toggle("Hide done", isOn: $hideDone).toggleStyle(.checkbox).font(.system(size: 11))
            }
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(AcqPhase.allCases) { phase in phaseColumn(phase) }
                }
            }
        }
        .cardStyle()
    }

    private func phaseColumn(_ phase: AcqPhase) -> some View {
        let items = roadmap.filter { $0.acqPhase == phase && !(hideDone && $0.isDone) }
            .sorted { ($0.isDone ? 1 : 0, $0.sort) < ($1.isDone ? 1 : 0, $1.sort) }
        let all = roadmap.filter { $0.acqPhase == phase }
        let progress = all.isEmpty ? 0 : Double(all.filter(\.isDone).count) / Double(all.count)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(phase.color).frame(width: 8, height: 8)
                Text(phase.label).font(.system(size: 13, weight: .bold))
                Spacer()
                Button { addingItemPhase = phase } label: { Image(systemName: "plus") }
                    .buttonStyle(.plain).foregroundStyle(DS.textSecondary)
            }
            Text(phase.hint).font(.system(size: 10)).foregroundStyle(DS.textTertiary)
            ProgressView(value: progress).tint(phase.color)
            ForEach(items) { item in roadmapTile(item) }
        }
        .padding(10)
        .frame(width: 250, alignment: .top)
        .background(DS.sidebarBg.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
    }

    private func roadmapTile(_ item: RoadmapItem) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Button { Task { await cycleStatus(item) } } label: {
                Image(systemName: item.isDone ? "checkmark.circle.fill" : item.status == "doing" ? "circle.lefthalf.filled" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(item.isDone ? DS.success : item.status == "doing" ? DS.brand : DS.textTertiary)
            }
            .buttonStyle(.plain)
            .help("Click to move: to do → doing → done")
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(item.isDone ? DS.textTertiary : DS.textPrimary)
                    .strikethrough(item.isDone)
                    .fixedSize(horizontal: false, vertical: true)
                if let m = item.metric, !m.isEmpty {
                    Label(m, systemImage: "target").font(.system(size: 10)).foregroundStyle(DS.textSecondary)
                }
                HStack(spacing: 6) {
                    if let o = item.owner { tag(o.capitalized, DS.ink) }
                    if let d = item.dueDate {
                        tag(d.formatted(.dateTime.month(.abbreviated).day()), item.isOverdue ? DS.danger : DS.textSecondary)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(9)
        .background(DS.cardBg, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(item.isOverdue ? DS.danger.opacity(0.4) : DS.cardBorder))
        .contentShape(Rectangle())
        .onTapGesture { editingItem = item }
    }

    private func tag(_ t: String, _ c: Color) -> some View {
        Text(t).font(.system(size: 9, weight: .semibold)).foregroundStyle(c)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(c.opacity(0.10), in: Capsule())
    }

    // MARK: - Experiments

    private var experimentsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel(text: "Experiments")
                Text("One channel or message at a time, with a target set before it starts")
                    .font(.system(size: 10)).foregroundStyle(DS.textTertiary)
                Spacer()
                Button { addingExperiment = true } label: { Label("New experiment", systemImage: "plus") }
                    .buttonStyle(.ink)
            }
            if experiments.isEmpty {
                Text("No experiments yet.").font(.system(size: 12)).foregroundStyle(DS.textTertiary)
            }
            ForEach(experiments) { ex in
                Button { editingExperiment = ex } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Text(ex.status.capitalized).font(.system(size: 10, weight: .bold))
                            .foregroundStyle(AcqExperiment.statusColor(ex.status))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(AcqExperiment.statusColor(ex.status).opacity(0.12), in: Capsule())
                            .frame(width: 76, alignment: .leading)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(ex.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.textPrimary)
                                if let c = ex.channel, !c.isEmpty { tag(c, DS.berry) }
                            }
                            if let h = ex.hypothesis, !h.isEmpty {
                                Text("Bet: \(h)").font(.system(size: 11)).foregroundStyle(DS.textSecondary)
                            }
                            HStack(spacing: 14) {
                                if let t = ex.target, !t.isEmpty { Label(t, systemImage: "target").font(.system(size: 10)).foregroundStyle(DS.textSecondary) }
                                if let s = ex.started_on { Text("Started \(s)").font(.system(size: 10)).foregroundStyle(DS.textTertiary) }
                            }
                            if let r = ex.result, !r.isEmpty {
                                Text(r).font(.system(size: 11)).foregroundStyle(DS.textPrimary).fixedSize(horizontal: false, vertical: true)
                            }
                            if let l = ex.learnings, !l.isEmpty {
                                Text("Learned: \(l)").font(.system(size: 11, weight: .medium)).foregroundStyle(DS.success)
                            }
                        }
                        Spacer()
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Rectangle().fill(DS.cardBorder.opacity(0.6)).frame(height: 0.5)
            }
        }
        .cardStyle()
    }

    // MARK: - Weekly table

    private var weeklyTable: some View {
        let shown = Array(weeks.reversed())
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Week by week")
            ScrollView(.horizontal) {
                Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 6) {
                    GridRow {
                        Text("Week of").font(.system(size: 9, weight: .bold)).foregroundStyle(DS.textTertiary)
                            .gridColumnAlignment(.leading)
                        ForEach(AcqFunnelStep.allCases) { s in
                            Text(s.label).font(.system(size: 9, weight: .bold)).foregroundStyle(DS.textTertiary)
                                .frame(width: 84, alignment: .trailing).multilineTextAlignment(.trailing)
                        }
                    }
                    ForEach(shown) { w in
                        GridRow {
                            Text(w.date.map { $0.formatted(.dateTime.month(.abbreviated).day()) } ?? w.week)
                                .font(.system(size: 11)).foregroundStyle(DS.textSecondary)
                            ForEach(AcqFunnelStep.allCases) { s in
                                let v = s.value(w)
                                Text(v == 0 ? "·" : "\(v)").font(.system(size: 12, weight: v > 0 ? .semibold : .regular))
                                    .monospacedDigit().foregroundStyle(v > 0 ? DS.textPrimary : DS.textTertiary)
                                    .drill(v == 0 ? nil : {
                                        let st = weekStart(w), q = s.drill(from: st, to: st.addingTimeInterval(7 * 86_400))
                                        return .query("\(s.label), week of \(drillDayTitle(st))", q.metric, from: q.from, to: q.to, key: q.key)
                                    }())
                            }
                        }
                    }
                }
            }
        }
        .cardStyle()
    }

    // MARK: - Data

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        let service = SupabaseAdminService.shared
        do {
            async let w = service.fetchAcquisitionWeekly(weeks: 12)
            async let r: [RoadmapItem] = service.acqFetch("acq_roadmap", order: "sort,created_at")
            async let e: [AcqExperiment] = service.acqFetch("acq_experiments", order: "created_at.desc")
            async let p = service.fetchCustomerProfiles()
            weeks = try await w
            roadmap = try await r
            experiments = try await e
            profiles = (try? await p) ?? []
            errorText = nil
        } catch {
            errorText = "Couldn't load: \(error.localizedDescription)"
        }
    }

    private func cycleStatus(_ item: RoadmapItem) async {
        let next = item.status == "todo" ? "doing" : item.status == "doing" ? "done" : "todo"
        do {
            let saved: RoadmapItem = try await SupabaseAdminService.shared.acqUpdate("acq_roadmap", match: item.id.uuidString, ["status": next])
            replaceItem(saved)
        } catch { errorText = "Couldn't update: \(error.localizedDescription)" }
    }

    private func replaceItem(_ item: RoadmapItem) {
        if let i = roadmap.firstIndex(where: { $0.id == item.id }) { roadmap[i] = item }
    }

    private func replaceExperiment(_ ex: AcqExperiment) {
        if let i = experiments.firstIndex(where: { $0.id == ex.id }) { experiments[i] = ex }
    }
}

// MARK: - Roadmap item sheet

private struct RoadmapItemSheet: View {
    let item: RoadmapItem?
    let phase: AcqPhase
    let onSaved: (RoadmapItem) -> Void
    let onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var detail = ""
    @State private var metric = ""
    @State private var owner = ""
    @State private var status = "todo"
    @State private var phaseRaw = AcqPhase.learn.rawValue
    @State private var hasDue = false
    @State private var due = Date()
    @State private var errorText: String?
    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(item == nil ? "New roadmap step" : "Edit roadmap step").font(DS.display(20)).tracking(-0.4)
            TextField("What needs doing", text: $title).textFieldStyle(.roundedBorder)
            VStack(alignment: .leading, spacing: 3) {
                Text("Detail").font(.system(size: 11, weight: .semibold))
                TextEditor(text: $detail).font(.system(size: 12)).frame(height: 90).padding(3)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(DS.cardBorder))
            }
            TextField("How we'll know it's done (metric)", text: $metric).textFieldStyle(.roundedBorder)
            HStack(spacing: 12) {
                Picker("Phase", selection: $phaseRaw) { ForEach(AcqPhase.allCases) { Text($0.label).tag($0.rawValue) } }
                Picker("Owner", selection: $owner) {
                    Text("Unassigned").tag("")
                    ForEach(CRMTeammate.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Picker("Status", selection: $status) {
                    Text("To do").tag("todo"); Text("Doing").tag("doing"); Text("Done").tag("done")
                }
            }
            HStack {
                Toggle("Due", isOn: $hasDue).toggleStyle(.checkbox)
                if hasDue { DatePicker("", selection: $due, displayedComponents: .date).labelsHidden() }
            }
            if let errorText { Text(errorText).font(.system(size: 11)).foregroundStyle(DS.danger) }
            HStack {
                if item != nil {
                    Button("Delete", role: .destructive) { confirmDelete = true }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(.outline)
                Button("Save") { Task { await save() } }.keyboardShortcut(.defaultAction).buttonStyle(.ink)
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 520)
        .background(DS.pageBg)
        .confirmationDialog("Delete this step?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { Task { await delete() } }
        }
        .onAppear {
            phaseRaw = phase.rawValue
            guard let item else { return }
            title = item.title; detail = item.detail ?? ""; metric = item.metric ?? ""
            owner = item.owner ?? ""; status = item.status
            if let d = item.dueDate { hasDue = true; due = d }
        }
    }

    private func save() async {
        let fields: [String: Any] = [
            "title": title.trimmingCharacters(in: .whitespaces),
            "detail": detail.isEmpty ? NSNull() : detail,
            "metric": metric.isEmpty ? NSNull() : metric,
            "owner": owner.isEmpty ? NSNull() : owner,
            "status": status, "phase": phaseRaw,
            "due_on": hasDue ? CRMDate.day.string(from: due) : NSNull(),
        ]
        do {
            let service = SupabaseAdminService.shared
            var insert = fields
            insert["sort"] = Int(Date().timeIntervalSince1970) % 1_000_000
            let saved: RoadmapItem = try await (item == nil
                ? service.acqInsert("acq_roadmap", insert)
                : service.acqUpdate("acq_roadmap", match: item!.id.uuidString, fields))
            onSaved(saved)
            dismiss()
        } catch { errorText = "Couldn't save: \(error.localizedDescription)" }
    }

    private func delete() async {
        guard let item else { return }
        do {
            try await SupabaseAdminService.shared.acqDelete("acq_roadmap", id: item.id)
            onDelete()
            dismiss()
        } catch { errorText = "Couldn't delete: \(error.localizedDescription)" }
    }
}

// MARK: - Experiment sheet

private struct ExperimentSheet: View {
    let experiment: AcqExperiment?
    let me: CRMTeammate
    let onSaved: (AcqExperiment) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var channel = ""
    @State private var hypothesis = ""
    @State private var target = ""
    @State private var status = "planned"
    @State private var started = Date()
    @State private var hasStarted = false
    @State private var result = ""
    @State private var learnings = ""
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(experiment == nil ? "New experiment" : "Experiment").font(DS.display(20)).tracking(-0.4)
            HStack {
                TextField("Name, e.g. #cookiedrop DMs", text: $title).textFieldStyle(.roundedBorder)
                TextField("Channel", text: $channel).textFieldStyle(.roundedBorder).frame(width: 150)
            }
            field("The bet", "If we… then… because…", $hypothesis, 60)
            TextField("Target, set before starting (e.g. 5 replies from 50 DMs)", text: $target).textFieldStyle(.roundedBorder)
            HStack {
                Picker("Status", selection: $status) { ForEach(AcqExperiment.statuses, id: \.self) { Text($0.capitalized).tag($0) } }
                    .frame(width: 200)
                Toggle("Started", isOn: $hasStarted).toggleStyle(.checkbox)
                if hasStarted { DatePicker("", selection: $started, displayedComponents: .date).labelsHidden() }
            }
            field("Result so far", "Numbers, not feelings", $result, 70)
            field("What we learned", "What we'll do differently", $learnings, 60)
            if let errorText { Text(errorText).font(.system(size: 11)).foregroundStyle(DS.danger) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(.outline)
                Button("Save") { Task { await save() } }.keyboardShortcut(.defaultAction).buttonStyle(.ink)
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 600)
        .background(DS.pageBg)
        .onAppear {
            guard let e = experiment else { return }
            title = e.title; channel = e.channel ?? ""; hypothesis = e.hypothesis ?? ""; target = e.target ?? ""
            status = e.status; result = e.result ?? ""; learnings = e.learnings ?? ""
            if let s = e.started_on, let d = CRMDate.day.date(from: s) { hasStarted = true; started = d }
        }
    }

    private func field(_ label: String, _ prompt: String, _ text: Binding<String>, _ h: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.system(size: 11, weight: .semibold))
            Text(prompt).font(.system(size: 10)).foregroundStyle(DS.textTertiary)
            TextEditor(text: text).font(.system(size: 12)).frame(height: h).padding(3)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(DS.cardBorder))
        }
    }

    private func save() async {
        func v(_ s: String) -> Any { s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? NSNull() : s }
        var fields: [String: Any] = [
            "title": title.trimmingCharacters(in: .whitespaces), "channel": v(channel),
            "hypothesis": v(hypothesis), "target": v(target), "status": status,
            "started_on": hasStarted ? CRMDate.day.string(from: started) : NSNull(),
            "result": v(result), "learnings": v(learnings),
        ]
        if (status == "done" || status == "stopped") && experiment?.ended_on == nil {
            fields["ended_on"] = CRMDate.day.string(from: Date())
        }
        if experiment == nil { fields["owner"] = me.rawValue }
        do {
            let service = SupabaseAdminService.shared
            let saved: AcqExperiment = try await (experiment == nil
                ? service.acqInsert("acq_experiments", fields)
                : service.acqUpdate("acq_experiments", match: experiment!.id.uuidString, fields))
            onSaved(saved)
            dismiss()
        } catch { errorText = "Couldn't save: \(error.localizedDescription)" }
    }
}
