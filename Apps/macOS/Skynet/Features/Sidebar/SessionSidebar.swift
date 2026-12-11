import SkynetCore
import SwiftUI

enum SessionSidebarAction: Hashable {
    case newSession
    case addProject
    case session(SessionID)
    case project(ProjectID)
}

struct SessionSidebarRequest: Equatable {
    let action: SessionSidebarAction
    private let id = UUID()
}

struct SessionSidebar: View {
    @Bindable var model: AppModel
    let onSearch: () -> Void
    @Binding var navigationRequest: SessionSidebarRequest?

    @State private var isImporterPresented = false
    @State private var expansion = SidebarExpansionState()
    @State private var selectedSessionIDs: Set<SessionID> = []
    @State private var pendingDeletion: Set<SessionID> = []
    @State private var pendingProjectRemoval: Project?
    @State private var projectToRename: Project?
    @State private var projectNameDraft = ""
    @State private var machineFilterID: BackendID?
    @State private var isNewSessionMenuPresented = false
    @AppStorage("sidebarGroupingMode") private var grouping: SidebarGrouping = .recent
    @AppStorage("showSidebarPriority") private var showsPriority = true

    var body: some View {
        sessionList
        .fileImporter(
            isPresented: $isImporterPresented,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                model.addProject(url: url)
            }
        }
        .onAppear {
            expansion.initialize(machines: model.machines, projects: model.projects)
            if let id = model.selectedSessionID { selectedSessionIDs = [id] }
        }
        .onChange(of: model.machines.map(\.id)) { _, _ in synchronizeExpansion() }
        .onChange(of: model.visibleMachines.map(\.id)) { _, ids in
            if let machineFilterID, !ids.contains(machineFilterID) { self.machineFilterID = nil }
        }
        .onChange(of: model.projects.map(\.id)) { _, _ in synchronizeExpansion() }
        .onChange(of: model.selectedSessionID) { _, id in
            if let id, !selectedSessionIDs.contains(id) {
                selectedSessionIDs = [id]
            } else if id == nil {
                selectedSessionIDs.removeAll()
            }
        }
        .onChange(of: navigationRequest, initial: true) { _, request in
            guard let request else { return }
            navigationRequest = nil
            handle(request.action)
        }
        .confirmationDialog(
            deletionTitle,
            isPresented: deletionConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) { deletePendingSessions() }
            Button("Cancel", role: .cancel) { pendingDeletion.removeAll() }
        } message: {
            Text("Permanently deletes the selected conversations and their cached transcripts. Project files are kept.")
        }
        .confirmationDialog(
            "Remove \(pendingProjectRemoval?.name ?? "project")?",
            isPresented: Binding(
                get: { pendingProjectRemoval != nil },
                set: { if !$0 { pendingProjectRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Remove Project", role: .destructive) {
                guard let project = pendingProjectRemoval else { return }
                model.removeProject(project)
                selectedSessionIDs.formIntersection(model.sessions.map(\.id))
                pendingProjectRemoval = nil
            }
            Button("Cancel", role: .cancel) { pendingProjectRemoval = nil }
        } message: {
            Text("Removes this project and its cached sessions from Skynet. Project files and original conversations are kept.")
        }
        .alert("Rename Project", isPresented: Binding(
            get: { projectToRename != nil },
            set: { if !$0 { projectToRename = nil } }
        )) {
            TextField("Project name", text: $projectNameDraft)
            Button("Save") {
                if let projectToRename { model.renameProject(projectToRename, to: projectNameDraft) }
                projectToRename = nil
            }
            Button("Cancel", role: .cancel) { projectToRename = nil }
        }
    }

    private var sessionList: some View {
        let projects = model.filteredProjects
        let machines = sidebarMachines
        let projectsByMachine = Dictionary(grouping: projects, by: model.backendID(for:))
        let sessionsByProject = grouping == .project ? Dictionary(grouping: model.sessions, by: \.projectID) : [:]
        let sessions = grouping == .project ? [] : SessionLibraryQuery.visibleSessions(
            model.sessions,
            projectBackends: Dictionary(uniqueKeysWithValues: projects.map { ($0.id, model.backendID(for: $0)) }),
            machineIDs: Set(machines.map(\.id)),
            localBackend: DiscoveredMachine.local.id
        )
        let pinned = grouping == .pinned
            ? sessions.filter { $0.pinMode != nil }.sorted { $0.updatedAt > $1.updatedAt }
            : []
        let scheduled = grouping == .scheduled ? scheduledSessions(from: sessions) : []
        let shownSessionIDs: [SessionID] = switch grouping {
        case .recent: sessions.map(\.id)
        case .pinned: pinned.map(\.id)
        case .scheduled: scheduled.map(\.session.id)
        case .project:
            machines.filter { expansion.contains($0.id) }
                .flatMap { projectsByMachine[$0.id, default: []] }
                .filter { expansion.contains($0.id) }
                .flatMap { sessionsByProject[$0.id, default: []] }
                .filter { $0.isArchived != true }
                .map(\.id)
        }
        let sidebarSelection = selectedSessionIDs.intersection(shownSessionIDs)
        let isEmpty = grouping != .project && shownSessionIDs.isEmpty
        return VStack(spacing: 0) {
            SidebarControls(
                model: model,
                grouping: $grouping,
                machineFilterID: $machineFilterID,
                showsPriority: $showsPriority,
                isNewSessionMenuPresented: $isNewSessionMenuPresented,
                onSearch: onSearch,
                onAddProject: { isImporterPresented = true },
                onExpandAll: { expansion.expandAll(machines: model.machines, projects: model.projects) },
                onCollapseAll: { expansion.collapseAll() }
            )

            List(selection: $selectedSessionIDs) {
                if grouping == .recent {
                    recentSections(sessions, selecting: sidebarSelection)
                } else if grouping == .pinned {
                    ForEach(pinned) { session in
                        sessionRow(session, selecting: sidebarSelection, context: sessionContext(session))
                    }
                } else if grouping == .scheduled {
                    ForEach(scheduled, id: \.session.id) { entry in
                        sessionRow(
                            entry.session,
                            selecting: sidebarSelection,
                            context: sessionContext(entry.session),
                            detail: entry.date.formatted(date: .abbreviated, time: .shortened)
                        )
                    }
                } else {
                    ForEach(machines) { machine in
                        SidebarDisclosureRow(
                            isExpanded: expansion.contains(machine.id),
                            action: { expansion.toggle(machine.id) }
                        ) {
                            Image(systemName: machine.sshAlias == nil ? "desktopcomputer" : "server.rack")
                                .foregroundStyle(.secondary)
                                .frame(width: 16)
                            Text(machine.name)
                                .fontWeight(.semibold)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Circle()
                                .fill(machineStatusColor(machine))
                                .frame(width: 6, height: 6)
                                .accessibilityHidden(true)
                        }
                        .help(machineStatusDescription(machine))
                        .accessibilityValue(machineStatusDescription(machine))

                        if expansion.contains(machine.id) {
                            ForEach(projectsByMachine[machine.id, default: []]) { project in
                                let projectSessions = sessionsByProject[project.id, default: []]
                                let activeSessions = SessionLibraryQuery.sessions(projectSessions, in: project, query: "")
                                let archivedSessions = projectSessions.filter { $0.isArchived == true }
                                let hasRunningSession = projectSessions.contains(where: model.isSessionRunning)
                                SidebarDisclosureRow(
                                    isExpanded: expansion.contains(project.id),
                                    action: {
                                        model.select(project: project)
                                        expansion.toggle(project.id)
                                    }
                                ) {
                                    Image(systemName: "folder")
                                        .foregroundStyle(.secondary)
                                        .frame(width: 16)
                                    Text(project.name)
                                        .fontWeight(.medium)
                                        .lineLimit(1)
                                    if project.metadata["pinned"] == "true" {
                                        Image(systemName: "pin.fill")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.leading, 9)
                                .help(project.rootPath ?? project.name)
                                .contextMenu {
                                    projectLaunchActions(project)
                                    Divider()
                                    Button(project.metadata["pinned"] == "true" ? "Unpin" : "Pin",
                                           systemImage: "pin") {
                                        model.setProjectPinned(project, pinned: project.metadata["pinned"] != "true")
                                    }
                                    Button("Rename", systemImage: "pencil") {
                                        projectNameDraft = project.name
                                        projectToRename = project
                                    }
                                    Divider()
                                    if !activeSessions.isEmpty {
                                        Button("Archive chats", systemImage: "archivebox") {
                                            Task { await model.setProjectChatsArchived(project, archived: true) }
                                        }
                                        .disabled(!canNativelyArchive(activeSessions)
                                            || activeSessions.contains(where: model.isSessionRunning))
                                        .help("Native archive requires Codex sessions with provider thread IDs.")
                                    }
                                    if !archivedSessions.isEmpty {
                                        Button("Restore archived chats", systemImage: "tray.and.arrow.up") {
                                            Task { await model.setProjectChatsArchived(project, archived: false) }
                                        }
                                        .disabled(archivedSessions.contains(where: model.isSessionRunning))
                                    }
                                    Divider()
                                    if !projectSessions.isEmpty {
                                        Button("Delete all sessions in project", systemImage: "trash", role: .destructive) {
                                            requestDeletion(for: Set(projectSessions.map(\.id)))
                                        }
                                        .disabled(hasRunningSession)
                                    }
                                    Button("Remove project", systemImage: "xmark", role: .destructive) {
                                        pendingProjectRemoval = project
                                    }
                                    .disabled(hasRunningSession)
                                }

                                if expansion.contains(project.id) {
                                    ForEach(activeSessions) { session in
                                        sessionRow(session, selecting: sidebarSelection, indentation: 22)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .environment(\.defaultMinListRowHeight, 28)
            .overlay {
                if isEmpty {
                    sidebarEmptyState
                }
            }
            .onChange(of: selectedSessionIDs) { oldSelection, newSelection in
                updatePrimarySelection(from: oldSelection, to: newSelection, shown: shownSessionIDs)
            }
            .onDeleteCommand { requestDeletion(for: sidebarSelection) }
        }
    }

    private func handle(_ action: SessionSidebarAction) {
        switch action {
        case .newSession:
            isNewSessionMenuPresented = true
        case .addProject:
            isImporterPresented = true
        case .session(let id):
            if let session = model.sessions.first(where: { $0.id == id }) {
                reveal(session)
            }
        case .project(let id):
            if let project = model.projects.first(where: { $0.id == id }) {
                reveal(project)
            }
        }
    }

    private func reveal(_ project: Project) {
        let machineID = model.backendID(for: project)
        if let machineFilterID, machineFilterID != machineID { self.machineFilterID = nil }
        grouping = .project
        expansion.reveal(project.id, on: machineID)
        model.select(project: project)
        selectedSessionIDs = model.selectedSessionID.map { [$0] } ?? []
    }

    private func reveal(_ session: SessionRecord) {
        let project = model.projects.first { $0.id == session.projectID }
        let machineID = project.map(model.backendID(for:)) ?? session.backendID ?? DiscoveredMachine.local.id
        if let machineFilterID, machineFilterID != machineID { self.machineFilterID = nil }
        switch grouping {
        case .project:
            if let project {
                expansion.reveal(project.id, on: machineID)
            } else {
                grouping = .recent
            }
        case .pinned where session.pinMode == nil, .scheduled where model.nextScheduledMessage(for: session.id) == nil:
            grouping = .recent
        default:
            break
        }
        model.select(session: session)
        selectedSessionIDs = [session.id]
    }

    @ViewBuilder
    private func recentSections(_ sessions: [SessionRecord], selecting sidebarSelection: Set<SessionID>) -> some View {
        let priority = showsPriority
            ? sessions.filter {
                $0.pinMode == .global || $0.markedUnreadAt != nil || model.isSessionRunning($0)
            }.sorted { $0.updatedAt > $1.updatedAt }
            : []
        let priorityIDs = Set(priority.map(\.id))
        if !priority.isEmpty {
            Section("Priority") {
                ForEach(priority) { session in
                    sessionRow(session, selecting: sidebarSelection, context: sessionContext(session))
                }
            }
        }
        ForEach(SessionDateGrouping.groups(sessions.filter { !priorityIDs.contains($0.id) }),
                id: \.title) { group in
            Section(group.title) {
                ForEach(group.sessions) { session in
                    sessionRow(session, selecting: sidebarSelection, context: sessionContext(session))
                }
            }
        }
    }

    private var sidebarEmptyState: some View {
        let heading = switch grouping {
        case .pinned: "No pinned sessions"
        case .scheduled: "No scheduled messages"
        case .recent, .project: "No sessions"
        }
        return VStack(spacing: 8) {
            Image(systemName: grouping.systemImage).font(.title3)
            Text(heading).font(.callout)
        }
        .foregroundStyle(.secondary)
        .padding(14)
    }

    private var deletionTitle: String {
        pendingDeletion.count == 1 ? "Delete Session?" : "Delete \(pendingDeletion.count) Sessions?"
    }

    private var deletionConfirmationPresented: Binding<Bool> {
        Binding(
            get: { !pendingDeletion.isEmpty },
            set: { if !$0 { pendingDeletion.removeAll() } }
        )
    }

    private func updatePrimarySelection(
        from oldSelection: Set<SessionID>,
        to newSelection: Set<SessionID>,
        shown shownSessionIDs: [SessionID]
    ) {
        guard !newSelection.isEmpty else {
            // A filtering or grouping update can remove a selected List row.
            // Keep its detail visible until a different session is opened.
            if let current = model.selectedSessionID, shownSessionIDs.contains(current) {
                model.clearSessionSelection()
            }
            return
        }
        let added = newSelection.subtracting(oldSelection)
        let primaryID = shownSessionIDs.first(where: added.contains)
            ?? model.selectedSessionID.flatMap {
                newSelection.contains($0) && shownSessionIDs.contains($0) ? $0 : nil
            }
            ?? shownSessionIDs.first(where: newSelection.contains)
        guard let primaryID,
              primaryID != model.selectedSessionID,
              let session = model.sessions.first(where: { $0.id == primaryID }) else { return }
        model.select(session: session)
    }

    private func requestDeletion(for ids: Set<SessionID>) {
        guard !ids.isEmpty else { return }
        guard !model.sessions.contains(where: { ids.contains($0.id) && model.isSessionRunning($0) }) else {
            model.errorMessage = "Stop the running sessions before deleting them."
            return
        }
        pendingDeletion = ids
    }

    private func deletePendingSessions() {
        let targets = pendingDeletion
        pendingDeletion.removeAll()
        Task {
            let deleted = await model.deleteSessions(targets)
            selectedSessionIDs.subtract(deleted)
        }
    }

    private func synchronizeExpansion() {
        expansion.synchronize(machines: model.machines, projects: model.projects)
    }

    private func canNativelyArchive(_ sessions: [SessionRecord]) -> Bool {
        !sessions.isEmpty && sessions.allSatisfy {
            $0.providerID == .codex && $0.providerResumeToken != nil
        }
    }

    private func scheduledSessions(from sessions: [SessionRecord]) -> [ScheduledSidebarSession] {
        sessions.compactMap { session in
            model.nextScheduledMessage(for: session.id).map {
                ScheduledSidebarSession(session: session, date: $0)
            }
        }.sorted { $0.date == $1.date
            ? $0.session.id.description < $1.session.id.description : $0.date < $1.date
        }
    }

    private func machineStatusColor(_ machine: DiscoveredMachine) -> Color {
        guard machine.sshAlias != nil else { return .green }
        switch model.connectivity.hosts[machine.id] ?? .checking {
        case .reachable: return .green
        case .checking: return .secondary
        case .unavailable: return .orange
        }
    }

    private func machineStatusDescription(_ machine: DiscoveredMachine) -> String {
        guard machine.sshAlias != nil else {
            return model.machineErrors[machine.id] ?? "Local device"
        }
        switch model.connectivity.hosts[machine.id] ?? .checking {
        case .checking: return "Checking \(machine.name)…"
        case .reachable: return model.machineErrors[machine.id] ?? "\(machine.name): SSH connected"
        case .unavailable(let reason): return "\(machine.name): \(reason)"
        }
    }

    private var sidebarMachines: [DiscoveredMachine] {
        model.visibleMachines.filter { machineFilterID == nil || $0.id == machineFilterID }
    }

    private func sessionContext(_ session: SessionRecord) -> String? {
        let project = model.projects.first { $0.id == session.projectID }
        let backend = project.map(model.backendID(for:)) ?? session.backendID
        if let backend, backend != DiscoveredMachine.local.id,
           let machine = model.machines.first(where: { $0.id == backend })?.name {
            return [machine, project?.name].compactMap { $0 }.joined(separator: " · ")
        }
        return project?.name
    }

    private func sessionRow(
        _ session: SessionRecord,
        selecting sidebarSelection: Set<SessionID>,
        indentation: CGFloat = 0,
        context: String? = nil,
        detail: String? = nil
    ) -> some View {
        SessionSidebarRow(
            session: session,
            isRunning: model.isSessionRunning(session),
            providerName: model.providers.first(where: { $0.id == session.providerID })?.displayName
                ?? session.providerID.rawValue,
            context: context,
            detail: detail
        )
            .contentShape(Rectangle())
            .padding(.leading, indentation)
            .tag(session.id)
            .contextMenu {
                let targets = sidebarSelection.contains(session.id)
                    ? sidebarSelection : Set([session.id])
                let targetSessions = model.sessions.filter { targets.contains($0.id) }
                let hasRunningSession = targetSessions.contains(where: model.isSessionRunning)
                if targets.count == 1 {
                    Menu("Pin", systemImage: "pin") {
                        if session.projectID != nil {
                            Button("Pin in Project") {
                                model.setSessionPinMode(session, mode: .project)
                            }
                        }
                        Button("Pin Globally") {
                            model.setSessionPinMode(session, mode: .global)
                        }
                        if session.pinMode != nil {
                            Button("Unpin") { model.setSessionPinMode(session, mode: nil) }
                        }
                    }
                    Button("Mark as Unread", systemImage: "circle.fill") {
                        model.markSessionUnread(session)
                    }
                    Button("Copy Session ID", systemImage: "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(session.id.description, forType: .string)
                    }
                    Menu("Export", systemImage: "square.and.arrow.up") {
                        Button("JSON") { model.exportSession(session, format: .json) }
                        Button("Markdown") { model.exportSession(session, format: .markdown) }
                    }
                    if session.providerResumeToken != nil,
                       session.providerID == .codex || session.providerID == .claudeCode {
                        Button("Fork Current Session", systemImage: "square.on.square") {
                            Task { await model.forkSession(session) }
                        }
                        .disabled(hasRunningSession)
                    }
                    if let project = model.projects.first(where: { $0.id == session.projectID }) {
                        let projectSessions = model.sessions(for: project)
                        Divider()
                        projectLaunchActions(project)
                        Button("Delete All Sessions in Project", systemImage: "trash", role: .destructive) {
                            requestDeletion(for: Set(projectSessions.map(\.id)))
                        }
                        .disabled(projectSessions.contains(where: model.isSessionRunning))
                    }
                    Divider()
                }
                Button(targets.count == 1 ? "Archive" : "Archive \(targets.count) Sessions",
                       systemImage: "archivebox") {
                    Task {
                        let archived = await model.setSessionsArchived(targets, archived: true)
                        selectedSessionIDs.subtract(archived)
                    }
                }
                .disabled(!canNativelyArchive(targetSessions) || hasRunningSession)
                .help("Native archive requires Codex sessions with provider thread IDs.")
                Button(targets.count == 1 ? "Delete" : "Delete \(targets.count) Sessions",
                       systemImage: "trash", role: .destructive) {
                    requestDeletion(for: targets)
                }
                .disabled(hasRunningSession)
                if !sidebarSelection.isEmpty {
                    Divider()
                    Button("Clear Selection", systemImage: "xmark.circle") {
                        selectedSessionIDs.removeAll()
                        model.clearSessionSelection()
                    }
                }
            }
    }

    @ViewBuilder
    private func projectLaunchActions(_ project: Project) -> some View {
        Button("Open Project in VS Code", systemImage: "chevron.left.forwardslash.chevron.right") {
            model.openProjectInVSCode(project)
        }
        .disabled(project.rootPath == nil)
        Menu("New Session in Project", systemImage: "plus.bubble") {
            ForEach(model.providers, id: \.id) { provider in
                Button(provider.displayName) {
                    model.createSession(provider: provider, in: project)
                }
            }
        }
    }
}

private struct SidebarExpansionState {
    private var expandedMachines: Set<BackendID> = []
    private var expandedProjects: Set<ProjectID> = []
    private var knownMachines: Set<BackendID> = []
    private var knownProjects: Set<ProjectID> = []
    private var isInitialized = false

    func contains(_ id: BackendID) -> Bool { expandedMachines.contains(id) }
    func contains(_ id: ProjectID) -> Bool { expandedProjects.contains(id) }

    mutating func initialize(machines: [DiscoveredMachine], projects: [Project]) {
        guard !isInitialized else { return }
        isInitialized = true
        expandAll(machines: machines, projects: projects)
    }

    mutating func synchronize(machines: [DiscoveredMachine], projects: [Project]) {
        guard isInitialized else { return }
        let currentMachines = Set(machines.map(\.id))
        let currentProjects = Set(projects.map(\.id))
        expandedMachines.formUnion(currentMachines.subtracting(knownMachines))
        expandedProjects.formUnion(currentProjects.subtracting(knownProjects))
        knownMachines = currentMachines
        knownProjects = currentProjects
    }

    mutating func expandAll(machines: [DiscoveredMachine], projects: [Project]) {
        knownMachines = Set(machines.map(\.id))
        knownProjects = Set(projects.map(\.id))
        expandedMachines = knownMachines
        expandedProjects = knownProjects
    }

    mutating func collapseAll() {
        expandedMachines.removeAll()
        expandedProjects.removeAll()
    }

    mutating func reveal(_ projectID: ProjectID, on machineID: BackendID) {
        expandedMachines.insert(machineID)
        expandedProjects.insert(projectID)
    }

    mutating func toggle(_ id: BackendID) { expandedMachines.toggle(id) }
    mutating func toggle(_ id: ProjectID) { expandedProjects.toggle(id) }
}

private extension Set {
    mutating func toggle(_ element: Element) {
        if contains(element) {
            remove(element)
        } else {
            insert(element)
        }
    }
}

private struct ScheduledSidebarSession {
    let session: SessionRecord
    let date: Date
}

private struct SidebarDisclosureRow<Label: View>: View {
    let isExpanded: Bool
    let action: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                label
                Spacer(minLength: 0)
            }
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct SessionSidebarRow: View {
    let session: SessionRecord
    let isRunning: Bool
    let providerName: String
    let context: String?
    let detail: String?

    private var title: String { session.title ?? "New session" }

    var body: some View {
        HStack(spacing: 7) {
            ProviderIcon(providerID: session.providerID, isRunning: isRunning)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(session.markedUnreadAt == nil ? .regular : .semibold))
                    .lineLimit(1)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if session.pinMode != nil {
                Image(systemName: "pin.fill")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Pinned")
            }
            if session.markedUnreadAt != nil {
                Circle().fill(Color.accentColor).frame(width: 6, height: 6)
                    .accessibilityLabel("Unread")
            }
        }
        .frame(minHeight: 25)
        .padding(.vertical, 2)
        .help([title, providerName, context].compactMap { $0 }.joined(separator: "\n"))
        .accessibilityElement(children: .combine)
        .accessibilityHint([providerName, context].compactMap { $0 }.joined(separator: ", "))
    }
}
