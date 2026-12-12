import Foundation
import SkynetCore

/// Read-only projections for the sidebar and search.
enum SessionLibraryQuery {
    static func initialSelection(
        projects: [Project], sessions: [SessionRecord], disabled: Set<BackendID>,
        lastProject: ProjectID?, lastSession: SessionID?
    ) -> (project: ProjectID?, session: SessionID?) {
        let enabledProjects = projects.filter {
            !disabled.contains(BackendID($0.metadata["backendID"] ?? "local"))
        }
        let available = sessions.filter { !disabled.contains($0.backendID ?? BackendID("local")) }
        if let lastSession, let session = available.first(where: { $0.id == lastSession && $0.isArchived != true }),
           session.projectID == nil || enabledProjects.contains(where: { $0.id == session.projectID }) {
            return (session.projectID, session.id)
        }
        guard let project = enabledProjects.first(where: { $0.id == lastProject }) ?? enabledProjects.first else {
            return (nil, nil)
        }
        return (project.id, Self.sessions(available, in: project, query: "").first?.id)
    }

    static func projects(_ projects: [Project], sessions: [SessionRecord], query: String) -> [Project] {
        var occupied: Set<ProjectID> = []
        var matchingSessions: Set<ProjectID> = []
        for session in sessions {
            guard let projectID = session.projectID else { continue }
            if session.isArchived != true { occupied.insert(projectID) }
            if !query.isEmpty, sessionMatches(session, query: query) {
                matchingSessions.insert(projectID)
            }
        }
        var pinned: [Project] = []
        var other: [Project] = []
        for project in projects {
            let isPinned = project.metadata["pinned"] == "true"
            guard project.metadata["discovered"] != "true" || isPinned
                    || occupied.contains(project.id) else { continue }
            guard query.isEmpty || projectMatches(project, query: query)
                    || matchingSessions.contains(project.id) else { continue }
            if isPinned { pinned.append(project) }
            else { other.append(project) }
        }
        return pinned + other
    }

    static func sessions(_ sessions: [SessionRecord], in project: Project, query: String) -> [SessionRecord] {
        let visible = sessions.filter { $0.projectID == project.id && $0.isArchived != true }
            .sorted { lhs, rhs in
                if (lhs.pinMode != nil) != (rhs.pinMode != nil) { return lhs.pinMode != nil }
                return lhs.updatedAt > rhs.updatedAt
            }
        guard !query.isEmpty, !projectMatches(project, query: query) else { return visible }
        return visible.filter { sessionMatches($0, query: query) }
    }

    static func visibleSessions(
        _ sessions: [SessionRecord],
        projectBackends: [ProjectID: BackendID],
        machineIDs: Set<BackendID>,
        localBackend: BackendID
    ) -> [SessionRecord] {
        sessions.filter { session in
            guard session.isArchived != true else { return false }
            if let projectID = session.projectID {
                guard let backend = projectBackends[projectID] else { return false }
                return machineIDs.contains(backend)
            }
            return machineIDs.contains(session.backendID ?? localBackend)
        }
    }

    static func projectMatches(_ project: Project, query: String) -> Bool {
        project.name.localizedCaseInsensitiveContains(query)
            || (project.rootPath?.localizedCaseInsensitiveContains(query) ?? false)
    }

    static func sessionMatches(_ session: SessionRecord, query: String) -> Bool {
        (session.title ?? "New session").localizedCaseInsensitiveContains(query)
    }
}
