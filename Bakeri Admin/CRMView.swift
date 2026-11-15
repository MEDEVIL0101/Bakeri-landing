//
//  CRMView.swift
//  Bakeri Admin
//
//  Prospect pipeline, laid out like Salesforce Pipeline Inspection: a metrics
//  band (click a metric to filter), preset filters, a sortable list with
//  inline stage changes, and the stage board as a second tab. Click a row
//  for the detail pane (stage, owner, next step, notes, activity); tick rows
//  to email several at once. Emails go out through
//  send-team-email as whoever is working the list ("I am").
//  Focused on creators like Cookies by Steph: "Add creator" for people found
//  on social or by referral, and a fit filter that hides the tools-era
//  sign-ups the pipeline was first filled from.
//

import SwiftUI

struct CRMView: View {
    @AppStorage("crm.me") private var meRaw = CRMTeammate.harvey.rawValue
    @AppStorage("crm.replyTo") private var replyTo = "hello@bakeriapp.com"
    @AppStorage("crm.fitFilter") private var fitFilterRaw = FitFilter.creators.rawValue
    @AppStorage("crm.layout") private var layoutRaw = Layout.list.rawValue

    @State private var prospects: [CRMProspect] = []
    @State private var isLoading = false
    @State private var isSyncing = false
    @State private var errorText: String?
    @State private var syncText: String?

    @State private var search = ""
    @State private var ownerFilter: OwnerFilter = .all
    @State private var period: Period = .all
    @State private var metric: Metric = .open
    @State private var sort: SortKey = .score
    @State private var ascending = false
    @State private var selectedId: UUID?
    @State private var checked: Set<UUID> = []
    @State private var compose: ComposeRequest?
    @State private var showingAdd = false

    private var me: CRMTeammate { CRMTeammate(rawValue: meRaw) ?? .harvey }
    private var fitFilter: FitFilter { FitFilter(rawValue: fitFilterRaw) ?? .creators }
    private var layout: Layout { Layout(rawValue: layoutRaw) ?? .list }

    enum Layout: String { case list, board }

    enum OwnerFilter: String, CaseIterable { case all = "Everyone", mine = "Mine", unassigned = "Unassigned" }

    enum FitFilter: String, CaseIterable {
        case creators = "Creators", tools = "Tools-era", all = "All fits"
        func includes(_ fit: CRMFit) -> Bool {
            switch self {
            case .creators: return fit != .tools
            case .tools:    return fit == .tools
            case .all:      return true
            }
        }
    }

    enum Period: String, CaseIterable {
        case all = "All time", week = "This week", month = "This month", d30 = "Last 30 days", d90 = "Last 90 days"
        var start: Date? {
            let cal = Calendar.current
            switch self {
            case .all:   return nil
            case .week:  return cal.dateInterval(of: .weekOfYear, for: .now)?.start
            case .month: return cal.dateInterval(of: .month, for: .now)?.start
            case .d30:   return cal.date(byAdding: .day, value: -30, to: .now)
            case .d90:   return cal.date(byAdding: .day, value: -90, to: .now)
            }
        }
    }

    /// The tiles in the band. Each one is also the table's filter.
    enum Metric: String, CaseIterable, Identifiable {
        case open, new, contacted, replied, onboarding, won, lost, due, hot, quiet
        var id: String { rawValue }
        var label: String {
            switch self {
            case .open:       return "Open pipeline"
            case .new:        return "New"
            case .contacted:  return "Contacted"
            case .replied:    return "Replied"
            case .onboarding: return "Onboarding"
            case .won:        return "Won"
            case .lost:       return "Lost"
            case .due:        return "Follow-ups due"
            case .hot:        return "Hot"
            case .quiet:      return "Gone quiet"
            }
        }
        var help: String {
            switch self {
            case .open:  return "Everyone not yet won or lost"
            case .due:   return "Open prospects whose next step is due today or overdue"
            case .hot:   return "Open prospects with a lead score of 60+"
            case .quiet: return "Contacted more than 14 days ago with no reply"
            default:     return "Prospects at this stage"
            }
        }
        func includes(_ p: CRMProspect) -> Bool {
            switch self {
            case .open:       return p.crmStage.isOpen
            case .new:        return p.crmStage == .new
            case .contacted:  return p.crmStage == .contacted
            case .replied:    return p.crmStage == .replied
            case .onboarding: return p.crmStage == .onboarding
            case .won:        return p.crmStage == .won
            case .lost:       return p.crmStage == .lost
            case .due:        return p.crmStage.isOpen && p.isNextStepDue
            case .hot:        return p.crmStage.isOpen && p.leadScore >= 60
            case .quiet:
                guard p.crmStage == .contacted, let c = p.lastContacted else { return false }
                return Intel.days(since: c) > 14
            }
        }
        var alert: Bool { self == .due || self == .quiet }
    }

    enum SortKey: String {
        case name = "Name", score = "Lead score", fit = "Fit", stage = "Stage", owner = "Owner",
             next = "Next step", contact = "Last contact", added = "Added"
    }

    struct ComposeRequest: Identifiable {
        let id = UUID()
        let recipients: [CRMProspect]
    }

    /// Everything the band's filters allow, before a metric is picked.
    private var scoped: [CRMProspect] {
        let from = period.start
        return prospects.filter { p in
            if let uid = p.user_id, StarredUsers.shared.isTeam(uid) { return false }
            if !fitFilter.includes(p.crmFit) { return false }
            switch ownerFilter {
            case .all: break
            case .mine: if p.owner != me.rawValue { return false }
            case .unassigned: if p.owner != nil { return false }
            }
            if let from, (CRMDate.parse(p.created_at) ?? .distantPast) < from { return false }
            if !search.isEmpty && !p.matches(search) { return false }
            return true
        }
    }

    private var rows: [CRMProspect] {
        let r = scoped.filter(metric.includes)
        let order = CRMStage.allCases
        let sorted: [CRMProspect]
        switch sort {
        case .name:    sorted = r.sorted { $0.displayName.localizedCompare($1.displayName) == .orderedAscending }
        case .score:   sorted = r.sorted { $0.leadScore > $1.leadScore }
        case .fit:     sorted = r.sorted { $0.crmFit.label < $1.crmFit.label }
        case .stage:   sorted = r.sorted { (order.firstIndex(of: $0.crmStage) ?? 0) < (order.firstIndex(of: $1.crmStage) ?? 0) }
        case .owner:   sorted = r.sorted { ($0.owner ?? "~") < ($1.owner ?? "~") }
        case .next:    sorted = r.sorted { ($0.nextStepDate ?? .distantFuture) < ($1.nextStepDate ?? .distantFuture) }
        case .contact: sorted = r.sorted { ($0.lastContacted ?? .distantPast) > ($1.lastContacted ?? .distantPast) }
        case .added:   sorted = r.sorted { $0.created_at > $1.created_at }
        }
        return ascending ? sorted.reversed() : sorted
    }

    private var selected: CRMProspect? { prospects.first { $0.id == selectedId } }

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            band
            statusLine
            HSplitView {
                Group {
                    if isLoading && prospects.isEmpty {
                        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if layout == .list {
                        listView
                    } else {
                        boardView
                    }
                }
                .frame(minWidth: 560, maxWidth: .infinity, maxHeight: .infinity)
                if let p = selected {
                    VStack(spacing: 0) {
                        HStack {
                            Spacer()
                            Button { selectedId = nil } label: { Image(systemName: "xmark") }
                                .buttonStyle(.plain).foregroundStyle(DS.textSecondary).padding(10)
                                .help("Close")
                        }
                        .background(DS.pageBg)
                        CRMProspectDetail(
                            prospect: p, me: me,
                            onSave: { fields in await save(p.id, fields) },
                            onStage: { stage in await move(p.id, to: stage) },
                            onEmail: { compose = ComposeRequest(recipients: [p]) }
                        )
                        .id(p.id)
                    }
                    .frame(minWidth: 380, idealWidth: 420, maxWidth: 540, maxHeight: .infinity)
                }
            }
        }
        .background(DS.pageBg)
        .task { await load() }
        .sheet(isPresented: $showingAdd) {
            CRMAddProspectSheet(me: me) { p in
                prospects.insert(p, at: 0)
                selectedId = p.id
                if !fitFilter.includes(p.crmFit) { fitFilterRaw = FitFilter.all.rawValue }
                metric = .open
            }
        }
        .sheet(item: $compose) { req in
            CRMComposeSheet(recipients: req.recipients, me: me, replyTo: $replyTo) { updated in
                replace(updated)
            } onDone: {
                checked.removeAll()
            }
        }
    }

    // MARK: - Title bar

    private var titleBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "person.crop.rectangle.stack.fill")
                .font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 34, height: 34).background(DS.berry, in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 0) {
                Text("Prospects").font(.system(size: 11)).foregroundStyle(DS.textSecondary)
                Menu {
                    ForEach(FitFilter.allCases, id: \.self) { f in
                        Button(f == .creators ? "Creator pipeline" : f == .tools ? "Tools-era list" : "Everyone") { fitFilterRaw = f.rawValue }
                    }
                } label: {
                    Text(fitFilter == .creators ? "Creator pipeline" : fitFilter == .tools ? "Tools-era list" : "Everyone")
                        .font(.system(size: 16, weight: .bold)).foregroundStyle(DS.textPrimary)
                }
                .menuStyle(.borderlessButton).fixedSize()
            }
            Spacer()
            if let syncText { Text(syncText).font(.system(size: 11)).foregroundStyle(DS.textSecondary) }
            Picker("", selection: $meRaw) {
                ForEach(CRMTeammate.allCases) { Text("I’m \($0.label)").tag($0.rawValue) }
            }
            .labelsHidden().frame(width: 120)
            HStack(spacing: 0) {
                segButton("arrow.clockwise", "Refresh") { Task { await load() } }
                Divider().frame(height: 18)
                segButton("envelope", checked.isEmpty ? "Email selected prospects" : "Email \(checked.count) selected") {
                    compose = ComposeRequest(recipients: prospects.filter { checked.contains($0.id) && $0.hasEmail })
                }
                .disabled(checked.isEmpty)
                Divider().frame(height: 18)
                Menu {
                    Button("Import tools-era sign-ups") { Task { await sync() } }.disabled(isSyncing)
                    if !checked.isEmpty { Button("Clear selection (\(checked.count))") { checked.removeAll() } }
                } label: { Image(systemName: "ellipsis") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 34)
            }
            .padding(.vertical, 4)
            .background(DS.cardBg, in: Capsule())
            .overlay(Capsule().strokeBorder(DS.cardBorderStrong))
            Button { showingAdd = true } label: { Label("Add creator", systemImage: "plus") }
                .buttonStyle(.ink)
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(DS.cardBg)
    }

    private func segButton(_ icon: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12, weight: .medium)).frame(width: 34, height: 20)
        }
        .buttonStyle(.plain).foregroundStyle(DS.textPrimary).help(help)
    }

    // MARK: - Metrics band

    private var band: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 18) {
                HStack(spacing: 0) {
                    tab("List", .list)
                    tab("Board", .board)
                }
                Spacer()
                bandFilter("Added", period.rawValue) {
                    ForEach(Period.allCases, id: \.self) { p in Button(p.rawValue) { period = p } }
                }
                bandFilter("Owner", ownerFilter == .mine ? "Me (\(me.label))" : ownerFilter.rawValue) {
                    ForEach(OwnerFilter.allCases, id: \.self) { o in Button(o == .mine ? "Me (\(me.label))" : o.rawValue) { ownerFilter = o } }
                }
                bandFilter("Fit", fitFilter.rawValue) {
                    ForEach(FitFilter.allCases, id: \.self) { f in Button(f.rawValue) { fitFilterRaw = f.rawValue } }
                }
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
                    TextField("", text: $search, prompt: Text("Search").foregroundStyle(.white.opacity(0.5)))
                        .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(.white)
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.white.opacity(0.6))
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
                .frame(width: 200)
                .overlay(Capsule().strokeBorder(.white.opacity(0.35)))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Metric.allCases) { m in metricTile(m) }
                }
            }
        }
        .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 14)
        .background(DS.ink)
    }

    private func tab(_ title: String, _ l: Layout) -> some View {
        let on = layout == l
        return Button { layoutRaw = l.rawValue } label: {
            VStack(spacing: 6) {
                Text(title).font(.system(size: 13, weight: on ? .bold : .regular))
                    .foregroundStyle(on ? .white : .white.opacity(0.6))
                Rectangle().fill(on ? Color.white : .clear).frame(height: 2)
            }
            .frame(width: 70)
        }
        .buttonStyle(.plain)
    }

    private func bandFilter<Content: View>(_ label: String, _ value: String, @ViewBuilder items: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.7))
            Menu { items() } label: {
                HStack(spacing: 6) {
                    Text(value).font(.system(size: 12, weight: .semibold))
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .overlay(Capsule().strokeBorder(.white.opacity(0.35)))
                .contentShape(Capsule())
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
    }

    private func metricTile(_ m: Metric) -> some View {
        let n = scoped.filter(m.includes).count
        let on = metric == m
        return Button { metric = m } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(m.label).font(.system(size: 11, weight: .medium))
                    if m.alert && n > 0 { Circle().fill(DS.pink).frame(width: 6, height: 6) }
                }
                .foregroundStyle(.white.opacity(on ? 1 : 0.75))
                Text("\(n)").font(DS.display(26)).monospacedDigit().foregroundStyle(.white)
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .frame(minWidth: 96, alignment: .leading)
            .background(on ? Color.white.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? Color.white.opacity(0.35) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(m.help)
    }

    // MARK: - Status line

    private var statusLine: some View {
        var filters = [metric.label, fitFilter.rawValue]
        if period != .all { filters.append("Added \(period.rawValue.lowercased())") }
        if ownerFilter != .all { filters.append(ownerFilter == .mine ? "Owner: \(me.label)" : "Unassigned") }
        if !search.isEmpty { filters.append("“\(search)”") }
        return HStack(spacing: 6) {
            Text("\(rows.count) item\(rows.count == 1 ? "" : "s")").fontWeight(.semibold)
            Text("·")
            Text("Sorted by \(sort.rawValue.lowercased())")
            Text("·")
            Text("Filtered by \(filters.joined(separator: ", "))")
            Spacer()
            if let errorText { Text(errorText).foregroundStyle(DS.danger).lineLimit(1) }
        }
        .font(.system(size: 11))
        .foregroundStyle(DS.textSecondary)
        .padding(.horizontal, 20).padding(.vertical, 8)
        .background(DS.chip.opacity(0.6))
        .overlay(alignment: .bottom) { Rectangle().fill(DS.cardBorder).frame(height: 1) }
    }

    // MARK: - List

    private var listView: some View {
        let allChecked = !rows.isEmpty && rows.allSatisfy { checked.contains($0.id) }
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button {
                    if allChecked { checked.subtract(rows.map(\.id)) } else { checked.formUnion(rows.map(\.id)) }
                } label: {
                    Image(systemName: allChecked ? "checkmark.square.fill" : "square")
                        .foregroundStyle(allChecked ? DS.ink : DS.textTertiary)
                }
                .buttonStyle(.plain).frame(width: 30)
                Text("#").frame(width: 28, alignment: .leading)
                header(.name, minWidth: 220)
                header(.score, width: 110)
                header(.fit, width: 110)
                header(.stage, width: 130)
                header(.owner, width: 90)
                header(.next, minWidth: 200)
                header(.contact, width: 110)
                header(.added, width: 90)
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(DS.textSecondary)
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(DS.cardBg)
            .overlay(alignment: .bottom) { Rectangle().fill(DS.cardBorder).frame(height: 1) }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { i, p in
                        listRow(p, index: i + 1)
                    }
                    if rows.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "tray").font(.system(size: 28)).foregroundStyle(DS.textTertiary)
                            Text(prospects.isEmpty ? "No prospects yet. Add the first creator." : "Nothing matches these filters.")
                                .font(.system(size: 13)).foregroundStyle(DS.textSecondary)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 60)
                    }
                }
            }
            .background(DS.cardBg)
        }
        .scrollsHorizontally(minWidth: 1160)
    }

    private func header(_ key: SortKey, width: CGFloat? = nil, minWidth: CGFloat? = nil) -> some View {
        Button {
            if sort == key { ascending.toggle() } else { sort = key; ascending = false }
        } label: {
            HStack(spacing: 4) {
                Text(key.rawValue)
                if sort == key { Image(systemName: ascending ? "arrow.up" : "arrow.down").font(.system(size: 9, weight: .bold)) }
                Spacer(minLength: 0)
            }
            .foregroundStyle(sort == key ? DS.textPrimary : DS.textSecondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(width: width, alignment: .leading)
        .frame(minWidth: minWidth, maxWidth: minWidth == nil ? nil : .infinity, alignment: .leading)
    }

    private func listRow(_ p: CRMProspect, index: Int) -> some View {
        let isSel = p.id == selectedId
        let isChecked = checked.contains(p.id)
        return HStack(spacing: 0) {
            Button {
                if isChecked { checked.remove(p.id) } else { checked.insert(p.id) }
            } label: {
                Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                    .foregroundStyle(isChecked ? DS.ink : DS.textTertiary)
            }
            .buttonStyle(.plain).frame(width: 30)
            Text("\(index)").font(.system(size: 11)).foregroundStyle(DS.textTertiary).frame(width: 28, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.displayName).font(.system(size: 13, weight: .medium)).foregroundStyle(DS.brandDark).lineLimit(1)
                HStack(spacing: 6) {
                    if let b = p.business_name, !b.isEmpty, b != p.displayName {
                        Text(b).lineLimit(1)
                    }
                    Text(p.contactLine).lineLimit(1)
                }
                .font(.system(size: 10.5)).foregroundStyle(DS.textTertiary)
            }
            .frame(minWidth: 220, maxWidth: .infinity, alignment: .leading)
            Group {
                if p.crmStage.isOpen {
                    pill("\(p.leadTier.label) · \(p.leadScore)", p.leadTier.color)
                } else {
                    Text("—").foregroundStyle(DS.textTertiary)
                }
            }
            .frame(width: 110, alignment: .leading)
            pill(p.crmFit.label, p.crmFit.color).frame(width: 110, alignment: .leading)
            Menu {
                ForEach(CRMStage.allCases) { s in
                    Button(s.label) { Task { await move(p.id, to: s) } }
                }
            } label: {
                HStack(spacing: 5) {
                    Circle().fill(p.crmStage.color).frame(width: 7, height: 7)
                    Text(p.crmStage.label).font(.system(size: 12))
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(DS.textTertiary)
                }
                .foregroundStyle(DS.textPrimary)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .frame(width: 130, alignment: .leading)
            Text(p.owner.map { $0.capitalized } ?? "—").font(.system(size: 12))
                .foregroundStyle(p.owner == nil ? DS.textTertiary : DS.textPrimary)
                .frame(width: 90, alignment: .leading)
            HStack(spacing: 6) {
                if let step = p.next_step, !step.isEmpty {
                    Text(step).lineLimit(1).foregroundStyle(DS.textPrimary)
                    if let d = p.nextStepDate {
                        Text(d.formatted(.dateTime.month(.abbreviated).day()))
                            .fontWeight(p.isNextStepDue ? .semibold : .regular)
                            .foregroundStyle(p.isNextStepDue ? DS.danger : DS.textSecondary)
                    }
                } else {
                    Text("No next step").foregroundStyle(DS.textTertiary)
                }
            }
            .font(.system(size: 12))
            .frame(minWidth: 200, maxWidth: .infinity, alignment: .leading)
            Text(p.lastContacted.map { CRMDate.relative($0) } ?? "Never").font(.system(size: 12))
                .foregroundStyle(p.lastContacted == nil ? DS.textTertiary : DS.textPrimary)
                .frame(width: 110, alignment: .leading)
            Text(CRMDate.parse(p.created_at).map { $0.formatted(.dateTime.month(.abbreviated).day()) } ?? "—")
                .font(.system(size: 12)).foregroundStyle(DS.textSecondary)
                .frame(width: 90, alignment: .leading)
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
        .background(isSel ? DS.brandLight : (index % 2 == 0 ? DS.pageBg.opacity(0.5) : DS.cardBg))
        .overlay(alignment: .bottom) { Rectangle().fill(DS.cardBorder.opacity(0.7)).frame(height: 0.5) }
        .contentShape(Rectangle())
        .onTapGesture { selectedId = isSel ? nil : p.id }
        .draggable(p.id.uuidString)
    }

    private func pill(_ text: String, _ color: Color) -> some View {
        Text(text).font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(color.opacity(0.35)))
    }

    // MARK: - Board

    private var boardView: some View {
        let stages = metric == .lost ? CRMStage.allCases : CRMStage.allCases.filter { $0 != .lost }
        let base = scoped
        return ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(stages) { stage in column(stage, items: base.filter { $0.crmStage == stage }) }
            }
            .padding(16)
        }
    }

    private func column(_ stage: CRMStage, items unsorted: [CRMProspect]) -> some View {
        let items = unsorted
            .sorted { ($0.isNextStepDue ? 0 : 1, -$0.leadScore, $1.updated_at) < ($1.isNextStepDue ? 0 : 1, -$1.leadScore, $0.updated_at) }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(stage.color).frame(width: 8, height: 8)
                Text(stage.label).font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.textPrimary)
                Text("\(items.count)").font(.system(size: 11, weight: .semibold)).foregroundStyle(DS.textTertiary)
                Spacer()
                Menu {
                    Button("Select all \(items.count)") { checked.formUnion(items.map(\.id)) }
                    Button("Email all \(items.filter(\.hasEmail).count)…") { compose = ComposeRequest(recipients: items.filter(\.hasEmail)) }
                        .disabled(!items.contains(where: \.hasEmail))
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
            syncText = "Imported: \(r.inserted) new, \(r.moved_to_onboarding) to onboarding, \(r.moved_to_won) won"
            await load()
        } catch { errorText = "Import failed: \(error.localizedDescription)" }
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
                Text(prospect.contactLine).font(.system(size: 10)).foregroundStyle(DS.textTertiary).lineLimit(1)
                if let sells = prospect.sells, !sells.isEmpty {
                    Text(sells).font(.system(size: 10)).foregroundStyle(DS.textSecondary).lineLimit(1)
                }
                HStack(spacing: 4) {
                    if prospect.crmFit != .tools { chip(prospect.crmFit.label, prospect.crmFit.color) }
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
                fitCard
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
                    .disabled(!prospect.hasEmail)
                    .help(prospect.hasEmail ? "" : "Add an email address below first")
            }
            if let email = prospect.email, prospect.hasEmail { infoRow("envelope", email, copy: true) }
            if let phone = prospect.phone, !phone.isEmpty { infoRow("phone", phone, copy: true) }
            if let loc = prospect.location { infoRow("mappin.and.ellipse", loc) }
            HStack(spacing: 14) {
                if let h = prospect.instagramHandle, let url = CRMSocial.instagramURL(prospect.instagram_url) {
                    Link(destination: url) { Label("Instagram \(h)", systemImage: "camera").font(.system(size: 12)) }
                }
                if let h = prospect.tiktokHandle, let url = CRMSocial.tiktokURL(prospect.tiktok_url) {
                    Link(destination: url) { Label("TikTok \(h)", systemImage: "music.note").font(.system(size: 12)) }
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

    // MARK: Creator fit

    @State private var editEmail = ""
    @State private var editInstagram = ""
    @State private var editTiktok = ""
    @State private var editSells = ""
    @State private var editFollowers = ""
    @State private var editReferredBy = ""

    private var fitCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(text: "Creator fit")
                Spacer()
                Picker("Fit", selection: Binding(get: { prospect.crmFit },
                                                 set: { f in Task { await onSave(["fit": f.rawValue]) } })) {
                    ForEach(CRMFit.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 260)
            }
            VStack(alignment: .leading, spacing: 5) {
                ForEach(CRMFitCheck.allCases) { check in
                    Toggle(check.label, isOn: Binding(
                        get: { prospect.fit_checks.contains(check.rawValue) },
                        set: { on in
                            var checks = prospect.fit_checks.filter { $0 != check.rawValue }
                            if on { checks.append(check.rawValue) }
                            Task { await onSave(["fit_checks": checks]) }
                        }))
                    .toggleStyle(.checkbox).font(.system(size: 12))
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                fitField("Email", $editEmail, "name@example.com")
                fitField("Instagram", $editInstagram, "@handle or link")
                fitField("TikTok", $editTiktok, "@handle or link")
                fitField("Sells", $editSells, "e.g. decorated cookies, drops on Fridays")
                fitField("Followers", $editFollowers, "e.g. 4200")
                fitField("Referred by", $editReferredBy, "e.g. Cookies by Steph")
            }
            HStack {
                Spacer()
                Button("Save details") {
                    Task {
                        await onSave([
                            "email": nullable(editEmail), "instagram_url": nullable(editInstagram),
                            "tiktok_url": nullable(editTiktok), "sells": nullable(editSells),
                            "followers": Int(editFollowers.filter(\.isNumber)).map { $0 as Any } ?? NSNull(),
                            "referred_by": nullable(editReferredBy),
                        ])
                    }
                }
                .buttonStyle(.ink)
            }
        }
        .cardStyle(padding: 16)
    }

    private func fitField(_ label: String, _ text: Binding<String>, _ prompt: String) -> some View {
        GridRow {
            Text(label).font(.system(size: 12)).foregroundStyle(DS.textSecondary)
            TextField(prompt, text: text).textFieldStyle(.roundedBorder).font(.system(size: 12))
        }
    }

    private func nullable(_ s: String) -> Any {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? NSNull() : t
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
        editEmail = prospect.email ?? ""
        editInstagram = prospect.instagram_url ?? ""
        editTiktok = prospect.tiktok_url ?? ""
        editSells = prospect.sells ?? ""
        editFollowers = prospect.followers.map(String.init) ?? ""
        editReferredBy = prospect.referred_by ?? ""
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
                Text(recipients.prefix(4).compactMap(\.email).joined(separator: ", ") + (recipients.count > 4 ? " +\(recipients.count - 4) more" : ""))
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
            guard let to = p.email, p.hasEmail else {
                failures.append("\(p.displayName): no email address")
                continue
            }
            let subj = CRMTemplate.fill(subject, for: p, sender: me)
            let text = CRMTemplate.fill(bodyText, for: p, sender: me)
            do {
                try await service.sendTeamEmail(to: to, subject: subj, html: CRMTemplate.html(from: text),
                                                sender: me.rawValue, replyTo: reply)
                sentCount += 1
                try? await service.addActivity(prospectId: p.id, kind: "email", subject: subj, body: text, author: me.rawValue)
                var fields: [String: Any] = ["last_contacted_at": ISO8601DateFormatter().string(from: Date())]
                if p.crmStage == .new { fields["stage"] = CRMStage.contacted.rawValue }
                if let updated = try? await service.updateProspect(id: p.id, fields) { onUpdated(updated) }
                NotificationCenter.default.post(name: .crmActivityAdded, object: p.id)
            } catch {
                failures.append("\(to): \(error.localizedDescription)")
            }
        }
    }
}

// MARK: - Add creator

/// For creators found on Instagram/TikTok or by referral. Only a name or a
/// handle is required; email can come later.
private struct CRMAddProspectSheet: View {
    let me: CRMTeammate
    let onAdded: (CRMProspect) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var business = ""
    @State private var instagram = ""
    @State private var tiktok = ""
    @State private var email = ""
    @State private var city = ""
    @State private var sells = ""
    @State private var followers = ""
    @State private var referredBy = ""
    @State private var source = "creator_outreach"
    @State private var fit: CRMFit = .creator
    @State private var checks: Set<String> = []
    @State private var notes = ""
    @State private var isSaving = false
    @State private var errorText: String?

    private let sources: [(String, String)] = [
        ("creator_outreach", "Found them on social"),
        ("referral", "Referred by a vendor"),
        ("inbound", "They came to us"),
        ("manual", "Other"),
    ]

    private var canSave: Bool {
        ![name, business, instagram, tiktok, email].allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Add a creator").font(DS.display(22)).tracking(-0.4)
                Text("Someone like Cookies by Steph: a maker with a following who could sell through their Bakerï link. A name or a handle is enough to start.")
                    .font(.system(size: 12)).foregroundStyle(DS.textSecondary)
            }
            HStack(alignment: .top, spacing: 20) {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                    row("Name", $name, "Stephanie")
                    row("Business", $business, "Cookies by Steph")
                    row("Instagram", $instagram, "@handle or link")
                    row("TikTok", $tiktok, "@handle or link")
                    row("Email", $email, "Optional for now")
                    row("City", $city, "Toronto")
                    row("Sells", $sells, "Decorated cookies, Friday drops")
                    row("Followers", $followers, "e.g. 4200")
                    GridRow {
                        Text("How we found them").font(.system(size: 12)).foregroundStyle(DS.textSecondary)
                        Picker("", selection: $source) {
                            ForEach(sources, id: \.0) { Text($0.1).tag($0.0) }
                        }.labelsHidden()
                    }
                    if source == "referral" {
                        row("Referred by", $referredBy, "Cookies by Steph")
                    }
                }
                .frame(width: 400)
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(text: "Fit")
                    Picker("", selection: $fit) {
                        ForEach(CRMFit.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    SectionLabel(text: "Like Steph?").padding(.top, 6)
                    ForEach(CRMFitCheck.allCases) { check in
                        Toggle(check.label, isOn: Binding(
                            get: { checks.contains(check.rawValue) },
                            set: { if $0 { checks.insert(check.rawValue) } else { checks.remove(check.rawValue) } }))
                        .toggleStyle(.checkbox).font(.system(size: 12))
                    }
                    SectionLabel(text: "Notes").padding(.top, 6)
                    TextEditor(text: $notes)
                        .font(.system(size: 12)).frame(height: 70).padding(4)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(DS.cardBorder))
                }
            }
            if let errorText {
                Text(errorText).font(.system(size: 11)).foregroundStyle(DS.danger)
            }
            HStack {
                Text("Owner: \(me.label)").font(.system(size: 11)).foregroundStyle(DS.textTertiary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(.outline)
                Button("Add to pipeline") { Task { await save() } }
                    .keyboardShortcut(.defaultAction).buttonStyle(.ink)
                    .disabled(!canSave || isSaving)
            }
        }
        .padding(24)
        .frame(width: 760)
        .background(DS.pageBg)
    }

    private func row(_ label: String, _ text: Binding<String>, _ prompt: String) -> some View {
        GridRow {
            Text(label).font(.system(size: 12)).foregroundStyle(DS.textSecondary)
            TextField(prompt, text: text).textFieldStyle(.roundedBorder).font(.system(size: 12))
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        func value(_ s: String) -> Any {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? NSNull() : t
        }
        let fields: [String: Any] = [
            "name": value(name), "business_name": value(business),
            "instagram_url": value(instagram), "tiktok_url": value(tiktok),
            "email": value(email), "city": value(city), "sells": value(sells),
            "followers": Int(followers.filter(\.isNumber)).map { $0 as Any } ?? NSNull(),
            "referred_by": source == "referral" ? value(referredBy) : NSNull(),
            "sources": [source], "fit": fit.rawValue, "fit_checks": Array(checks),
            "notes": value(notes), "owner": me.rawValue, "stage": CRMStage.new.rawValue,
            "first_seen_at": ISO8601DateFormatter().string(from: Date()),
        ]
        do {
            let p = try await SupabaseAdminService.shared.insertProspect(fields)
            try? await SupabaseAdminService.shared.addActivity(
                prospectId: p.id, kind: "note", body: "Added to the pipeline", author: me.rawValue)
            onAdded(p)
            dismiss()
        } catch {
            errorText = "Couldn't add: \(error.localizedDescription)"
        }
    }
}
