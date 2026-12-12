import SkynetMobile
import Foundation
import SwiftUI

/// Destinations pushed onto the compact-width navigation stack.
public enum AppDestination: Hashable {
    case project(Project)
    case session(AgentSession)

    // A title refresh must not replace the open screen and discard its draft.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case let (.session(a), .session(b)): a.id == b.id
        case let (.project(a), .project(b)): a.id == b.id
        default: false
        }
    }

    public func hash(into hasher: inout Hasher) {
        switch self {
        case .session(let session): hasher.combine(session.id)
        case .project(let project): hasher.combine(project.id)
        }
    }
}

/// Both layouts read the same project → session path. Compact back gestures
/// update the split-view selection, and switching columns replaces the path.
@MainActor
@Observable
public final class AppRouter {
    public var compactPath: [AppDestination] = []

    public var selectedProject: Project? {
        guard case .project(let project) = compactPath.first else { return nil }
        return project
    }

    public var selectedSession: AgentSession? {
        guard case .session(let session) = compactPath.last else { return nil }
        return session
    }

    public init() {}

    public func open(project: Project) {
        compactPath = [.project(project)]
    }

    public func open(session: AgentSession, in project: Project? = nil) {
        if selectedSession?.id == session.id { return }
        if let project = project ?? selectedProject, project.id == session.projectID {
            compactPath = [.project(project), .session(session)]
        } else {
            compactPath = [.session(session)]
        }
    }

    public func refreshSelected(session: AgentSession) {
        guard selectedSession?.id == session.id else { return }
        compactPath[compactPath.count - 1] = .session(session)
    }

    public func popToRoot() {
        compactPath.removeAll()
    }

    public func popToProjectList() {
        if selectedSession != nil { compactPath.removeLast() }
    }
}
