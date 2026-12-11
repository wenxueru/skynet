import SkynetCore
import SwiftUI

struct SkynetSearchPalette: View {
    let model: AppModel
    let onDismiss: () -> Void
    let onAction: (SessionSidebarAction) -> Void

    @State private var query = ""
    @State private var scope: Scope = .all
    @State private var highlightedID: SessionSidebarAction?
    @FocusState private var isSearchFocused: Bool

    private enum Scope: String, CaseIterable {
        case all = "All"
        case sessions = "Sessions"
        case projects = "Projects"
        case actions = "Actions"
    }

    private struct Result: Identifiable {
        var id: SessionSidebarAction { action }
        let title: String
        var detail: String? = nil
        var icon = "bubble.left"
        var providerID: ProviderID? = nil
        let action: SessionSidebarAction
    }

    private struct Group: Identifiable {
        var id: String { title }
        let title: String
        let results: [Result]
    }

    var body: some View {
        let groups = resultGroups
        let results = groups.flatMap(\.results)
        let selection = results.first { $0.id == highlightedID } ?? results.first

        GeometryReader { geometry in
            ZStack {
                Color.black.opacity(0.32)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onDismiss)
                    .accessibilityHidden(true)

                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Search Skynet", text: $query)
                            .textFieldStyle(.plain)
                            .focused($isSearchFocused)
                            .accessibilityLabel("Search Skynet")
                            .onSubmit(openHighlightedResult)
                            .onKeyPress(keys: [.upArrow, .downArrow]) { key in
                                guard !results.isEmpty else { return .ignored }
                                moveSelection(by: key.key == .upArrow ? -1 : 1, through: results)
                                return .handled
                            }
                        Button(action: onDismiss) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.cancelAction)
                        .accessibilityLabel("Close search")
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 49)

                    Picker("Search scope", selection: $scope) {
                        ForEach(Scope.allCases, id: \.self) { scope in
                            Text(scope.rawValue).tag(scope)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)

                    Divider()

                    if results.isEmpty {
                        ContentUnavailableView("No results", systemImage: "magnifyingglass")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        resultsList(groups, selectedID: selection?.id)
                    }
                }
                .frame(width: min(570, geometry.size.width * 0.88),
                       height: min(438, geometry.size.height * 0.84))
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                .overlay {
                    RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary)
                        .allowsHitTesting(false)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .shadow(color: .black.opacity(0.28), radius: 24, y: 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .defaultFocus($isSearchFocused, true)
        .task {
            // The menu shortcut returns focus to the window after presenting the palette.
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            isSearchFocused = true
        }
        .onChange(of: query) { _, _ in highlightedID = nil }
        .onChange(of: scope) { _, _ in
            highlightedID = nil
            isSearchFocused = true
        }
        .onExitCommand(perform: onDismiss)
    }

    private var resultGroups: [Group] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let machines = Dictionary(uniqueKeysWithValues: model.visibleMachines.map { ($0.id, $0.name) })
        let projects = model.filteredProjects.filter { machines[model.backendID(for: $0)] != nil }
        let matchingProjects = term.isEmpty ? projects : projects.filter {
            SessionLibraryQuery.projectMatches($0, query: term)
        }
        var groups: [Group] = []

        if scope == .all || scope == .actions {
            let actions = [
                Result(title: "New session", icon: "square.and.pencil", action: .newSession),
                Result(title: "Add project…", icon: "folder.badge.plus", action: .addProject)
            ]
            groups.append(Group(title: "Quick actions", results: actions.filter {
                term.isEmpty || $0.title.localizedCaseInsensitiveContains(term)
            }))
        }

        if scope == .all || scope == .sessions {
            let projectsByID = Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0) })
            let matchingProjectIDs = Set(matchingProjects.map(\.id))
            let matching = SessionLibraryQuery.visibleSessions(
                model.sessions,
                projectBackends: Dictionary(uniqueKeysWithValues: projects.map { ($0.id, model.backendID(for: $0)) }),
                machineIDs: Set(machines.keys),
                localBackend: DiscoveredMachine.local.id
            ).filter { session in
                term.isEmpty || session.projectID.map(matchingProjectIDs.contains) == true
                    || SessionLibraryQuery.sessionMatches(session, query: term)
            }.sorted { $0.updatedAt > $1.updatedAt }
            let sessions = term.isEmpty && scope == .all ? matching.prefix(7) : matching[...]
            groups.append(Group(title: term.isEmpty ? "Recent sessions" : "Sessions", results: sessions.map { session in
                let project = session.projectID.flatMap { projectsByID[$0] }
                let backend = project.map(model.backendID(for:)) ?? session.backendID ?? DiscoveredMachine.local.id
                let detail = [project?.name, machines[backend]].compactMap { $0 }.joined(separator: " · ")
                return Result(title: session.title ?? "New session",
                              detail: detail, providerID: session.providerID, action: .session(session.id))
            }))
        }

        if scope == .projects || (scope == .all && !term.isEmpty) {
            groups.append(Group(title: "Projects", results: matchingProjects.map { project in
                Result(title: project.name,
                       detail: machines[model.backendID(for: project)], icon: "folder", action: .project(project.id))
            }))
        }
        return groups.filter { !$0.results.isEmpty }
    }

    private func resultsList(_ groups: [Group], selectedID: SessionSidebarAction?) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(groups) { group in
                        Text(group.title)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.top, 9)
                            .padding(.bottom, 3)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(group.results) { result in
                            Button { open(result) } label: {
                                HStack(spacing: 9) {
                                    if let provider = result.providerID {
                                        ProviderIcon(providerID: provider, isRunning: false)
                                    } else {
                                        Image(systemName: result.icon)
                                            .foregroundStyle(.secondary)
                                            .frame(width: 20)
                                    }
                                    Text(result.title).lineLimit(1)
                                    Spacer(minLength: 8)
                                    if let detail = result.detail {
                                        Text(detail)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .frame(height: 31)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(MenuRowButtonStyle(isPresented: selectedID == result.id))
                            .accessibilityAddTraits(selectedID == result.id ? .isSelected : [])
                            .id(result.id)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 9)
            }
            .onChange(of: selectedID) { _, id in
                if let id { scroll.scrollTo(id) }
            }
        }
    }

    private func moveSelection(by offset: Int, through results: [Result]) {
        let index = results.firstIndex { $0.id == highlightedID } ?? 0
        highlightedID = results[min(max(index + offset, 0), results.count - 1)].id
    }

    private func openHighlightedResult() {
        let results = resultGroups.flatMap(\.results)
        if let result = results.first(where: { $0.id == highlightedID }) ?? results.first {
            open(result)
        }
    }

    private func open(_ result: Result) {
        onDismiss()
        onAction(result.action)
    }
}
