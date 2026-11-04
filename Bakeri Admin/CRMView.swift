//
//  CRMView.swift
//  Bakeri Admin
//
//  Prospect pipeline, Salesforce-style: one column per stage, drag a card to
//  move it, click it for the detail pane (stage, owner, next step, notes,
//  activity), tick cards to email several at once. Emails go out through
//  send-team-email as whoever is working the list ("I am").
//

import SwiftUI

struct CRMView: View {
    @AppStorage("crm.me") private var meRaw = CRMTeammate.harvey.rawValue
    @AppStorage("crm.replyTo") private var replyTo = "hello@bakeriapp.com"

    @State private var prospects: [CRMProspect] = []
    @State private var isLoading = false
    @State private var isSyncing = false
    @State private var errorText: String?
    @State private var syncText: String?

    @State private var search = ""
    @State private var ownerFilter: OwnerFilter = .all
    @State private var showLost = false
    @State private var selectedId: UUID?
    @State private var checked: Set<UUID> = []
    @State private var compose: ComposeRequest?

    private var me: CRMTeammate { CRMTeammate(rawValue: meRaw) ?? .harvey }

    enum OwnerFilter: String, CaseIterable { case all = "Everyone", mine = "Mine", unassigned = "Unassigned" }

    struct ComposeRequest: Identifiable {
        let id = UUID()
        let recipients: [CRMProspect]
    }

    private var visible: [CRMProspect] {
        prospects.filter { p in
            if !search.isEmpty && !p.matches(search) { return false }
            switch ownerFilter {
            case .all:        return true
            case .mine:       return p.owner == me.rawValue
            case .unassigned: return p.owner == nil
            }
        }
    }

    private var columns: [CRMStage] {
        showLost ? CRMStage.allCases : CRMStage.allCases.filter { $0 != .lost }
    }

    private var selected: CRMProspect? { prospects.first { $0.id == selectedId } }

    var body: some View {
        ZStack {
            DS.pageBg.ignoresSafeArea()
            VStack(spacing: 0) {
                toolbar
                Divider()
                if isLoading && prospects.isEmpty {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    HSplitView {
                        board.frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity)
                        detailPane.frame(minWidth: 360, idealWidth: 400, maxWidth: 520, maxHeight: .infinity)
                    }
                }
            }
        }
        .task { await load() }
        .sheet(item: $compose) { req in
            CRMComposeSheet(recipients: req.recipients, me: me, replyTo: $replyTo) { updated in
                replace(updated)
            } onDone: {
                checked.removeAll()
            }
        }
    }

    // MARK: - Toolbar

    private var toolbar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Pipeline").font(.system(size: 18, weight: .bold)).foregroundStyle(DS.textPrimary)
                    let open = prospects.filter { $0.crmStage.isOpen }.count
                    let won = prospects.filter { $0.crmStage == .won }.count
                    let due = prospects.filter { $0.crmStage.isOpen && $0.isNextStepDue }.count
                    Text("\(open) open prospects · \(won) won\(due > 0 ? " · \(due) follow-ups due" : "")")
                        .font(.system(size: 11)).foregroundStyle(DS.textSecondary)
                }
                Spacer()
                if let syncText {
                    Text(syncText).font(.system(size: 11)).foregroundStyle(DS.textSecondary)
                }
                Picker("I am", selection: $meRaw) {
                    ForEach(CRMTeammate.allCases) { Text("I’m \($0.label)").tag($0.rawValue) }
                }
                .frame(width: 130)
                Button {
                    compose = ComposeRequest(recipients: prospects.filter { checked.contains($0.id) })
                } label: {
                    Label(checked.isEmpty ? "Email selected" : "Email \(checked.count) selected", systemImage: "envelope")
                }
                .disabled(checked.isEmpty)
                Button {
                    Task { await sync() }
                } label: {
                    if isSyncing { ProgressView().scaleEffect(0.5).frame(width: 14, height: 14) }
                    else { Label("Sync sign-ups", systemImage: "arrow.triangle.2.circlepath") }
                }
                .disabled(isSyncing)
            }
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(DS.textTertiary)
                    TextField("Search name, email, city, notes", text: $search).textFieldStyle(.plain)
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(DS.cardBg)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(DS.cardBorder))
                .frame(maxWidth: 320)
                Picker("Owner", selection: $ownerFilter) {
                    ForEach(OwnerFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 260)
                Toggle("Show lost", isOn: $showLost).toggleStyle(.checkbox)
                if !checked.isEmpty {
                    Button("Clear selection") { checked.removeAll() }.buttonStyle(.link)
                }
                Spacer()
                if let errorText {
                    Text(errorText).font(.system(size: 11)).foregroundStyle(DS.danger).lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .background(DS.cardBg)
    }

    // MARK: - Board

    private var board: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(columns) { stage in column(stage) }
            }
            .padding(16)
        }
    }

    private func column(_ stage: CRMStage) -> some View {
        let items = visible.filter { $0.crmStage == stage }
            .sorted { ($0.isNextStepDue ? 0 : 1, -$0.leadScore, $1.updated_at) < ($1.isNextStepDue ? 0 : 1, -$1.leadScore, $0.updated_at) }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(stage.color).frame(width: 8, height: 8)
                Text(stage.label).font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.textPrimary)
                Text("\(items.count)").font(.system(size: 11, weight: .semibold)).foregroundStyle(DS.textTertiary)
                Spacer()
                Menu {
                    Button("Select all \(items.count)") { checked.formUnion(items.map(\.id)) }
                    Button("Email all \(items.count)…") { compose = ComposeRequest(recipients: items) }
                        .disabled(items.isEmpty)
                } label: { Image(systemName: "ellipsis") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 20)
            }
            Text(stage.hint).font(.system(size: 10)).foregroundStyle(DS.textTertiary)
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(items) { p in
                        CRMCard(prospect: p, isSelected: p.id == selectedId, isChecked: checked.contains(p.id)) {
                            if checked.contains(p.id) { checked.remove(p.id) } else { checked.insert(p.id) }
                        }
                        .onTapGesture { selectedId = p.id }
                        .draggable(p.id.uuidString)
                    }
                }
                .padding(.bottom, 40)
            }
        }
        .padding(10)
        .frame(width: 250)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(DS.sidebarBg.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .dropDestination(for: String.self) { ids, _ in
            let targets = ids.compactMap(UUID.init(uuidString:))
            Task { for id in targets { await move(id, to: stage) } }
            return !targets.isEmpty
        }
    }

    // MARK: - Detail

    @ViewBuilder
    private var detailPane: some View {
        if let p = selected {
            CRMProspectDetail(
                prospect: p, me: me,
                onSave: { fields in await save(p.id, fields) },
                onStage: { stage in await move(p.id, to: stage) },
                onEmail: { compose = ComposeRequest(recipients: [p]) }
            )
            .id(p.id)
        } else {
            EmptyDetailView(icon: "person.crop.rectangle.stack",
                            message: "Select a prospect to see their details.\nDrag cards between columns to move them.")
        }
    }

    // MARK: - Actions

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do { prospects = try await SupabaseAdminService.shared.fetchProspects(); errorText = nil }
        catch { errorText = "Couldn't load the pipeline: \(error.localizedDescription)" }
    }

    private func sync() async {
        isSyncing = true
        defer { isSyncing = false }
        do {
            let r = try await SupabaseAdminService.shared.syncProspects()
            syncText = "Synced: \(r.inserted) new, \(r.moved_to_onboarding) to onboarding, \(r.moved_to_won) won"
            await load()
        } catch { errorText = "Sync failed: \(error.localizedDescription)" }
    }

    private func replace(_ p: CRMProspect) {
        if let i = prospects.firstIndex(where: { $0.id == p.id }) { prospects[i] = p }
    }

    private func save(_ id: UUID, _ fields: [String: Any]) async {
        do { replace(try await SupabaseAdminService.shared.updateProspect(id: id, fields)); errorText = nil }
        catch { errorText = "Couldn't save: \(error.localizedDescription)" }
    }

    private func move(_ id: UUID, to stage: CRMStage) async {
        guard let p = prospects.first(where: { $0.id == id }), p.crmStage != stage else { return }
        do {
            replace(try await SupabaseAdminService.shared.updateProspect(id: id, ["stage": stage.rawValue]))
            try await SupabaseAdminService.shared.addActivity(
                prospectId: id, kind: "stage", body: "\(p.crmStage.label) → \(stage.label)", author: me.rawValue)
            NotificationCenter.default.post(name: .crmActivityAdded, object: id)
            errorText = nil
        } catch { errorText = "Couldn't move: \(error.localizedDescription)" }
    }
}

extension Notification.Name {
    static let crmActivityAdded = Notification.Name("crmActivityAdded")
}

// MARK: - Card

private struct CRMCard: View {
    let prospect: CRMProspect
    let isSelected: Bool
    let isChecked: Bool
    let onToggleCheck: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button(action: onToggleCheck) {
                Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isChecked ? DS.brand : DS.textTertiary)
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 4) {
                Text(prospect.displayName).font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DS.textPrimary).lineLimit(1)
                if let b = prospect.business_name, b != prospect.displayName {
                    Text(b).font(.system(size: 11)).foregroundStyle(DS.textSecondary).lineLimit(1)
                }
                Text(prospect.email).font(.system(size: 10)).foregroundStyle(DS.textTertiary).lineLimit(1)
                HStack(spacing: 4) {
                    if prospect.crmStage.isOpen {
                        chip("\(prospect.leadTier.label) \(prospect.leadScore)", prospect.leadTier.color)
                    }
                    if prospect.platform == "android" { chip("Android", DS.success) }
                    if prospect.platform == "ios" { chip("iPhone", DS.brand) }
                    if prospect.hasAccount { chip("Has account", DS.warning) }
                    if let o = prospect.owner { chip(o.capitalized, DS.textSecondary) }
                }
                if let step = prospect.next_step, !step.isEmpty {
                    Label(step + (prospect.next_step_on.map { " · \($0)" } ?? ""), systemImage: "flag")
                        .font(.system(size: 10, weight: prospect.isNextStepDue ? .semibold : .regular))
                        .foregroundStyle(prospect.isNextStepDue ? DS.danger : DS.textSecondary)
                        .lineLimit(1)
                }
                Text("Last contact \(CRMDate.relative(prospect.lastContacted))")
                    .font(.system(size: 10)).foregroundStyle(DS.textTertiary)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(DS.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8)
            .strokeBorder(isSelected ? DS.brand : DS.cardBorder, lineWidth: isSelected ? 1.5 : 1))
        .contentShape(Rectangle())
    }

    private func chip(_ text: String, _ color: Color) -> some View {
        Text(text).font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(color.opacity(0.12)).foregroundStyle(color)
            .clipShape(Capsule())
    }
}

// MARK: - Detail pane

private struct CRMProspectDetail: View {
    let prospect: CRMProspect
    let me: CRMTeammate
    let onSave: ([String: Any]) async -> Void
    let onStage: (CRMStage) async -> Void
    let onEmail: () -> Void

    @State private var nextStep = ""
    @State private var hasDate = false
    @State private var nextDate = Date()
    @State private var notes = ""
    @State private var lostReason = ""
    @State private var newNote = ""
    @State private var noteKind = "note"
    @State private var activities: [CRMActivity] = []
    @State private var saved = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                pipelineCard
                followUpCard
                logCard
                timeline
            }
            .padding(20)
        }
        .background(DS.pageBg)
        .onAppear(perform: reset)
        .task { await loadActivities() }
        .onReceive(NotificationCenter.default.publisher(for: .crmActivityAdded)) { note in
            if (note.object as? UUID) == prospect.id { Task { await loadActivities() } }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                InitialsAvatar(name: prospect.displayName, size: 44, color: prospect.crmStage.color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(prospect.displayName).font(.system(size: 17, weight: .bold)).foregroundStyle(DS.textPrimary)
                    if let b = prospect.business_name, b != prospect.displayName {
                        Text(b).font(.system(size: 12)).foregroundStyle(DS.textSecondary)
                    }
                }
                Spacer()
                Button(action: onEmail) { Label("Email", systemImage: "envelope.fill") }
                    .buttonStyle(.borderedProminent)
            }
            infoRow("envelope", prospect.email, copy: true)
            if let phone = prospect.phone, !phone.isEmpty { infoRow("phone", phone, copy: true) }
            if let loc = prospect.location { infoRow("mappin.and.ellipse", loc) }
            if let ig = prospect.instagram_url, !ig.isEmpty,
               let url = URL(string: ig.hasPrefix("http") ? ig : "https://instagram.com/\(ig.replacingOccurrences(of: "@", with: ""))") {
                Link(destination: url) {
                    Label(ig, systemImage: "camera").font(.system(size: 12))
                }
            }
            HStack(spacing: 4) {
                ForEach(prospect.sources, id: \.self) { s in
                    Text(CRMSource.label(s)).font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(DS.brandLight).foregroundStyle(DS.brand).clipShape(Capsule())
                }
            }
            Text("First seen \(prospect.firstSeen.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "—") · Last contact \(CRMDate.relative(prospect.lastContacted))")
                .font(.system(size: 11)).foregroundStyle(DS.textTertiary)
        }
        .cardStyle(padding: 16)
    }

    private func infoRow(_ icon: String, _ text: String, copy: Bool = false) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(DS.textTertiary).frame(width: 14)
            Text(text).font(.system(size: 12)).foregroundStyle(DS.textPrimary).textSelection(.enabled)
            if copy {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                } label: { Image(systemName: "doc.on.doc").font(.system(size: 10)) }
                .buttonStyle(.plain).foregroundStyle(DS.textTertiary)
            }
        }
    }

    private var pipelineCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Pipeline")
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text("Stage").font(.system(size: 12)).foregroundStyle(DS.textSecondary)
                    Picker("Stage", selection: Binding(get: { prospect.crmStage },
                                                       set: { s in Task { await onStage(s) } })) {
                        ForEach(CRMStage.allCases) { Text($0.label).tag($0) }
                    }.labelsHidden()
                }
                GridRow {
                    Text("Owner").font(.system(size: 12)).foregroundStyle(DS.textSecondary)
                    Picker("Owner", selection: Binding(get: { prospect.owner ?? "" },
                                                       set: { o in Task { await onSave(["owner": o.isEmpty ? NSNull() : o]) } })) {
                        Text("Unassigned").tag("")
                        ForEach(CRMTeammate.allCases) { Text($0.label).tag($0.rawValue) }
                    }.labelsHidden()
                }
                GridRow {
                    Text("Phone").font(.system(size: 12)).foregroundStyle(DS.textSecondary)
                    Picker("Platform", selection: Binding(get: { prospect.platform },
                                                          set: { v in Task { await onSave(["platform": v]) } })) {
                        Text("Unknown").tag("unknown")
                        Text("iPhone").tag("ios")
                        Text("Android").tag("android")
                    }.labelsHidden()
                }
            }
            if prospect.crmStage == .lost {
                HStack {
                    TextField("Why lost? (e.g. not baking any more, test account)", text: $lostReason)
                        .textFieldStyle(.roundedBorder)
                    Button("Save") { Task { await onSave(["lost_reason": lostReason]) } }
                }
            }
        }
        .cardStyle(padding: 16)
    }

    private var followUpCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Next step & notes")
            TextField("Next step, e.g. “Send web app link”", text: $nextStep).textFieldStyle(.roundedBorder)
            HStack {
                Toggle("Due", isOn: $hasDate).toggleStyle(.checkbox)
                if hasDate { DatePicker("", selection: $nextDate, displayedComponents: .date).labelsHidden() }
                Spacer()
            }
            TextEditor(text: $notes)
                .font(.system(size: 12))
                .frame(minHeight: 80)
                .padding(4)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(DS.cardBorder))
            HStack {
                if saved { Text("Saved").font(.system(size: 11)).foregroundStyle(DS.success) }
                Spacer()
                Button("Save") {
                    Task {
                        await onSave([
                            "next_step": nextStep.isEmpty ? NSNull() : nextStep,
                            "next_step_on": hasDate ? CRMDate.day.string(from: nextDate) : NSNull(),
                            "notes": notes.isEmpty ? NSNull() : notes,
                        ])
                        saved = true
                    }
                }
            }
        }
        .cardStyle(padding: 16)
        .onChange(of: nextStep) { saved = false }
        .onChange(of: notes) { saved = false }
    }

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Log activity")
            Picker("", selection: $noteKind) {
                Text("Note").tag("note")
                Text("Call").tag("call")
            }.pickerStyle(.segmented).labelsHidden().frame(width: 160)
            TextField(noteKind == "call" ? "What did you talk about?" : "Add a note", text: $newNote, axis: .vertical)
                .textFieldStyle(.roundedBorder).lineLimit(2...5)
            HStack {
                Spacer()
                Button("Add") {
                    Task {
                        try? await SupabaseAdminService.shared.addActivity(
                            prospectId: prospect.id, kind: noteKind, body: newNote, author: me.rawValue)
                        if noteKind == "call" {
                            await onSave(["last_contacted_at": ISO8601DateFormatter().string(from: Date())])
                        }
                        newNote = ""
                        await loadActivities()
                    }
                }
                .disabled(newNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .cardStyle(padding: 16)
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Activity")
            if activities.isEmpty {
                Text("Nothing logged yet.").font(.system(size: 12)).foregroundStyle(DS.textTertiary)
            }
            ForEach(activities) { a in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: a.icon).font(.system(size: 12)).foregroundStyle(DS.brand).frame(width: 16)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(a.subject ?? a.kind.capitalized).font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DS.textPrimary)
                            Spacer()
                            Text("\(a.author.capitalized) · \(CRMDate.relative(a.date))")
                                .font(.system(size: 10)).foregroundStyle(DS.textTertiary)
                        }
                        if let body = a.body, !body.isEmpty {
                            Text(body).font(.system(size: 11)).foregroundStyle(DS.textSecondary)
                                .lineLimit(a.kind == "email" ? 4 : nil).textSelection(.enabled)
                        }
                    }
                }
                Divider()
            }
        }
        .cardStyle(padding: 16)
    }

    private func reset() {
        nextStep = prospect.next_step ?? ""
        hasDate = prospect.nextStepDate != nil
        nextDate = prospect.nextStepDate ?? Date()
        notes = prospect.notes ?? ""
        lostReason = prospect.lost_reason ?? ""
        saved = false
    }

    private func loadActivities() async {
        activities = (try? await SupabaseAdminService.shared.fetchActivities(prospectId: prospect.id)) ?? []
    }
}

// MARK: - Composer

struct CRMComposeSheet: View {
    let recipients: [CRMProspect]
    let me: CRMTeammate
    @Binding var replyTo: String
    let onUpdated: (CRMProspect) -> Void
    let onDone: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var templateId = CRMTemplate.all[0].id
    @State private var subject = CRMTemplate.all[0].subject
    @State private var bodyText = CRMTemplate.all[0].body
    @State private var isSending = false
    @State private var sentCount = 0
    @State private var failures: [String] = []
    @State private var finished = false

    private var preview: CRMProspect? { recipients.first }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(recipients.count == 1 ? "Email \(recipients[0].displayName)" : "Email \(recipients.count) prospects")
                .font(.system(size: 17, weight: .bold))
            Text("From “\(me.label) at Bakerï” <hello@bakeriapp.com>. Each person gets their own copy; {{name}} becomes their first name.")
                .font(.system(size: 11)).foregroundStyle(DS.textSecondary)

            HStack {
                Picker("Template", selection: $templateId) {
                    ForEach(CRMTemplate.all) { Text($0.title).tag($0.id) }
                }
                .frame(width: 280)
                .onChange(of: templateId) {
                    if let t = CRMTemplate.all.first(where: { $0.id == templateId }) { subject = t.subject; bodyText = t.body }
                }
                Spacer()
                Text("Replies to").font(.system(size: 12)).foregroundStyle(DS.textSecondary)
                TextField("hello@bakeriapp.com", text: $replyTo).textFieldStyle(.roundedBorder).frame(width: 220)
            }
            TextField("Subject", text: $subject).textFieldStyle(.roundedBorder)
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    SectionLabel(text: "Message")
                    TextEditor(text: $bodyText)
                        .font(.system(size: 13))
                        .padding(4)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(DS.cardBorder))
                }
                if let p = preview {
                    VStack(alignment: .leading, spacing: 4) {
                        SectionLabel(text: "Preview for \(p.firstName)")
                        ScrollView {
                            Text(CRMTemplate.fill(bodyText, for: p, sender: me))
                                .font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading).padding(8)
                        }
                        .background(DS.pageBg).clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
            .frame(minHeight: 260)

            if isSending || finished {
                HStack {
                    if isSending { ProgressView().scaleEffect(0.6) }
                    Text("Sent \(sentCount) of \(recipients.count)\(failures.isEmpty ? "" : " · \(failures.count) failed")")
                        .font(.system(size: 12))
                }
                ForEach(failures, id: \.self) { Text($0).font(.system(size: 11)).foregroundStyle(DS.danger) }
            }

            HStack {
                Text(recipients.prefix(4).map(\.email).joined(separator: ", ") + (recipients.count > 4 ? " +\(recipients.count - 4) more" : ""))
                    .font(.system(size: 11)).foregroundStyle(DS.textTertiary).lineLimit(1)
                Spacer()
                Button(finished ? "Close" : "Cancel") { onDone(); dismiss() }
                    .keyboardShortcut(.cancelAction).disabled(isSending)
                if !finished {
                    Button("Send \(recipients.count == 1 ? "email" : "\(recipients.count) emails")") { Task { await send() } }
                        .buttonStyle(.borderedProminent)
                        .disabled(isSending || subject.trimmingCharacters(in: .whitespaces).isEmpty || bodyText.isEmpty || recipients.isEmpty)
                }
            }
        }
        .padding(24)
        .frame(width: 820, height: 600)
    }

    private func send() async {
        isSending = true
        defer { isSending = false; finished = true }
        let service = SupabaseAdminService.shared
        let reply = replyTo.trimmingCharacters(in: .whitespaces).isEmpty ? "hello@bakeriapp.com" : replyTo
        for p in recipients {
            let subj = CRMTemplate.fill(subject, for: p, sender: me)
            let text = CRMTemplate.fill(bodyText, for: p, sender: me)
            do {
                try await service.sendTeamEmail(to: p.email, subject: subj, html: CRMTemplate.html(from: text),
                                                sender: me.rawValue, replyTo: reply)
                sentCount += 1
                try? await service.addActivity(prospectId: p.id, kind: "email", subject: subj, body: text, author: me.rawValue)
                var fields: [String: Any] = ["last_contacted_at": ISO8601DateFormatter().string(from: Date())]
                if p.crmStage == .new { fields["stage"] = CRMStage.contacted.rawValue }
                if let updated = try? await service.updateProspect(id: p.id, fields) { onUpdated(updated) }
                NotificationCenter.default.post(name: .crmActivityAdded, object: p.id)
            } catch {
                failures.append("\(p.email): \(error.localizedDescription)")
            }
        }
    }
}
