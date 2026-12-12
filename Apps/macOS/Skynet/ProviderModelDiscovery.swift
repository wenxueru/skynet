import SkynetCore

enum ProviderModelDiscovery {
    struct Context: Equatable {
        let provider: AgentProviderDescriptor?
        let backendID: BackendID?
        let workingDirectory: String?
        let revision: Int

        @MainActor
        init(model: AppModel, revision: Int = 0) {
            let session = model.selectedSession
            provider = model.selectedProvider
            backendID = session?.backendID
            workingDirectory = session?.workingDirectory
            self.revision = revision
        }
    }

    struct Catalog: Sendable {
        var models: [ModelDescriptor] = []
        var defaultEfforts: [ModelID: ReasoningEffort] = [:]
        var error: String?
    }

    static func models(for provider: AgentProviderDescriptor?, backend: any ExecutionBackend,
                       workingDirectory: String?) async -> Catalog {
        guard let provider else { return Catalog() }
        if let configured = provider.models { return Catalog(models: configured) }
        switch provider.kind {
        case .codex:
            do {
                let catalog = try await CodexModelDiscovery.load(provider: provider, backend: backend,
                                                                  workingDirectory: workingDirectory)
                return Catalog(models: catalog.models, defaultEfforts: catalog.defaultEfforts)
            } catch {
                return Catalog(error: "Model discovery failed: \(error.localizedDescription)")
            }
        case .claudeCode:
            return Catalog(models: ModelCatalog.claudeCodeSnapshot.models)
        case .claudeCodeCompatible, .antigravity:
            return Catalog()
        }
    }
}

