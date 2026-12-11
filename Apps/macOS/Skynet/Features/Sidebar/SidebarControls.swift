import SkynetCore
import SwiftUI

enum SidebarGrouping: String, CaseIterable {
    case recent
    case project
    case pinned
    case scheduled

    var title: String {
        switch self {
        case .recent: "Recent"
        case .project: "Projects"
        case .pinned: "Pinned"
        case .scheduled: "Scheduled"
        }
    }

    var systemImage: String {
        switch self {
        case .recent: "clock"
        case .project: "folder"
        case .pinned: "pin"
        case .scheduled: "calendar"
        }
    }
}

struct SidebarControls: View {
    let model: AppModel
    @Binding var grouping: SidebarGrouping
    @Binding var machineFilterID: BackendID?
    @Binding var showsPriority: Bool
    @Binding var isNewSessionMenuPresented: Bool
    let onSearch: () -> Void
    let onAddProject: () -> Void
    let onExpandAll: () -> Void
    let onCollapseAll: () -> Void

    @State private var isDisplayMenuPresented = false
    @State private var isChoosingSidebarMachine = false
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 3) {
                Button {
                    isNewSessionMenuPresented.toggle()
                } label: {
                    sidebarHeaderRow(icon: "square.and.pencil") {
                        Text("New session").fontWeight(.semibold)
                        Spacer(minLength: 2)
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(MenuRowButtonStyle(isPresented: isNewSessionMenuPresented))
                .popover(isPresented: $isNewSessionMenuPresented, arrowEdge: .bottom) {
                    newSessionMenu
                }

                Button(action: onSearch) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(MenuRowButtonStyle())
                .help("Search Skynet (⌘F)")
                .accessibilityLabel("Search Skynet")

                sidebarActions
                    .frame(width: 30, height: 32)
            }

            sidebarDisplayMenu
        }
        .padding(.horizontal, 12)
        .padding(.top, 9)
        .padding(.bottom, 6)
    }

    private func sidebarHeaderRow<Content: View>(
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
                .frame(width: 18)
            content()
        }
        .font(.callout)
        .lineLimit(1)
        .padding(.horizontal, 8)
        .frame(height: 32)
        .contentShape(Rectangle())
    }

    private var newSessionMenu: some View {
        VStack(alignment: .leading, spacing: 2) {
            if model.selectedProject != nil {
                ForEach(model.providers, id: \.id) { provider in
                    sidebarMenuOption(provider.displayName) {
                        ProviderIcon(providerID: provider.id, isRunning: false)
                    } action: {
                        isNewSessionMenuPresented = false
                        model.createSession(provider: provider)
                    }
                }
            } else {
                sidebarMenuOption("Add Project…") {
                    Image(systemName: "folder.badge.plus")
                } action: {
                    isNewSessionMenuPresented = false
                    onAddProject()
                }
            }
        }
        .padding(8)
        .frame(width: 196)
    }

    private var sidebarDisplayMenu: some View {
        let machine = model.visibleMachines.first { $0.id == machineFilterID }
        let machineName = machine?.name ?? "All machines"

        return Button {
            isChoosingSidebarMachine = false
            isDisplayMenuPresented.toggle()
        } label: {
            sidebarHeaderRow(icon: grouping.systemImage) {
                Text(grouping.title)
                    .fontWeight(.medium)
                    .layoutPriority(1)
                Text("·").foregroundStyle(.secondary)
                Text(machineName)
                    .foregroundStyle(machine == nil ? Color.secondary : Color.accentColor)
                Spacer(minLength: 2)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(MenuRowButtonStyle(isPresented: isDisplayMenuPresented))
        .help("Change sidebar view or filter by machine")
        .accessibilityLabel("Sidebar view and machine")
        .accessibilityValue("\(grouping.title), \(machineName)")
        .popover(isPresented: $isDisplayMenuPresented, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                if isChoosingSidebarMachine {
                    sidebarMenuOption("Machines") {
                        Image(systemName: "chevron.left")
                    } action: {
                        isChoosingSidebarMachine = false
                    }
                    .accessibilityLabel("Back to sidebar options")

                    Divider().padding(.horizontal, 8)

                    ViewThatFits(in: .vertical) {
                        sidebarMachineOptions
                        ScrollView { sidebarMachineOptions }.frame(height: 238)
                    }
                    .frame(maxHeight: 238)
                } else {
                    Text("Sidebar view")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .accessibilityAddTraits(.isHeader)

                    ForEach(SidebarGrouping.allCases, id: \.self) { view in
                        sidebarMenuOption(view.title, isSelected: grouping == view) {
                            Image(systemName: view.systemImage)
                        } action: {
                            grouping = view
                            isDisplayMenuPresented = false
                        }
                    }

                    Divider().padding(.horizontal, 8).padding(.vertical, 4)

                    sidebarMenuOption("Machine", value: machineName) {
                        Image(systemName: "desktopcomputer")
                    } action: {
                        isChoosingSidebarMachine = true
                    }
                    .accessibilityLabel("Machine")
                    .accessibilityValue(machineName)
                    .help(machineName)

                    sidebarMenuOption("Priority in Recent", isSelected: showsPriority) {
                        Image(systemName: "flag")
                    } action: {
                        showsPriority.toggle()
                    }
                    .accessibilityValue(showsPriority ? "On" : "Off")
                }
            }
            .padding(8)
            .frame(width: 272)
        }
    }

    private var sidebarMachineOptions: some View {
        VStack(alignment: .leading, spacing: 2) {
            sidebarMenuOption("All machines", isSelected: machineFilterID == nil) {
                Image(systemName: "square.grid.2x2")
            } action: {
                selectSidebarMachine(nil)
            }

            ForEach(model.visibleMachines) { machine in
                sidebarMenuOption(machine.name, isSelected: machineFilterID == machine.id) {
                    Image(systemName: machine.sshAlias == nil ? "desktopcomputer" : "server.rack")
                } action: {
                    selectSidebarMachine(machine.id)
                }
                .help(machine.name)
            }
        }
    }

    private func selectSidebarMachine(_ id: BackendID?) {
        machineFilterID = id
        isDisplayMenuPresented = false
    }

    private func sidebarMenuOption<Icon: View>(
        _ title: String,
        value: String? = nil,
        isSelected: Bool = false,
        @ViewBuilder icon: () -> Icon,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                icon().foregroundStyle(.secondary).frame(width: 20)
                Text(title)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                if let value {
                    Text(value)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                } else if isSelected {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.semibold))
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(MenuRowButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var sidebarActions: some View {
        Menu {
            Button("Add Project…", systemImage: "folder.badge.plus") { onAddProject() }
            Button("Refresh Machines and Sessions", systemImage: "arrow.clockwise", action: model.refreshDiscovery)
                .disabled(model.isDiscovering)
            restoreArchivedMenu
            if grouping == .project {
                Divider()
                Button("Expand All", systemImage: "rectangle.expand.vertical") {
                    onExpandAll()
                }
                Button("Collapse All", systemImage: "rectangle.compress.vertical") {
                    onCollapseAll()
                }
            }
            Divider()
            Button("Settings…", systemImage: "gearshape") { openSettings() }
        } label: {
            Group {
                if model.isDiscovering {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "ellipsis")
                }
            }
            .foregroundStyle(.secondary)
            .frame(width: 28, height: 32)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Sidebar actions")
    }

    @ViewBuilder
    private var restoreArchivedMenu: some View {
        let archives = Dictionary(grouping: model.sessions.filter { $0.isArchived == true }, by: \.projectID)
        let machineNames = Dictionary(uniqueKeysWithValues: model.visibleMachines.map { ($0.id, $0.name) })
        let projects = model.projects.filter {
            archives[$0.id] != nil && machineNames[model.backendID(for: $0)] != nil
        }
        let loose = archives[nil, default: []].filter {
            machineNames[$0.backendID ?? DiscoveredMachine.local.id] != nil
        }
        if !projects.isEmpty || !loose.isEmpty {
            Menu("Restore Archived Chats", systemImage: "tray.and.arrow.up") {
                ForEach(projects) { project in
                    let machine = model.backendID(for: project)
                    let title = [project.name, machineNames[machine]].compactMap { $0 }.joined(separator: " · ")
                    Button(title) {
                        Task { await model.setProjectChatsArchived(project, archived: false) }
                    }
                    .disabled(archives[project.id, default: []].contains(where: model.isSessionRunning))
                }
                if !projects.isEmpty && !loose.isEmpty { Divider() }
                ForEach(loose) { session in
                    Button(session.title ?? "Untitled Session") {
                        Task { await model.setSessionsArchived([session.id], archived: false) }
                    }
                    .disabled(model.isSessionRunning(session))
                }
            }
        }
    }
}
