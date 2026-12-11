import Foundation

/// ACP v1 over stdio. Each turn owns its process and resumes by the
/// provider's session ID. Discovery opens a separate, read-only connection.
public enum AntigravityACP {
    static func launch(
        on backend: any ExecutionBackend,
        provider: AgentProviderDescriptor = .antigravity,
        cwd: String? = nil
    ) async throws -> any ExecutionProcess {
        var executable = provider.resolvedExecutableName ?? "agy"
        var arguments = provider.defaultArguments + ["acp"]
        if backend.kind == .ssh, executable == "agy" {
            executable = "/bin/sh"
            arguments = [
                "-c",
                #"if command -v agy >/dev/null 2>&1; then exec agy "$@"; fi; exec "$HOME/.local/bin/agy" "$@""#,
                "agy",
            ] + arguments
        }
        return try await backend.launch(ExecutionRequest(
            executable: executable, arguments: arguments, environment: provider.environment,
            workingDirectory: cwd, label: "antigravity-acp"
        ))
    }

    public static func list(
        on backend: any ExecutionBackend,
        provider: AgentProviderDescriptor = .antigravity
    ) async throws -> [DiscoveredSession] {
        try await read(on: backend, provider: provider) { process, input in
            var sessions: [DiscoveredSession] = []
            var cursor: String?
            var seenCursors = Set<String>()
            var seenIDs = Set<String>()
            let isoDate = ISO8601DateFormatter()
            isoDate.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let plainDate = ISO8601DateFormatter()
            repeat {
                let params: JSONValue = cursor.map { ["cursor": .string($0)] } ?? [:]
                let response = try await request(
                    "session/list", id: 1, params: params, process: process, input: &input
                )
                guard let rows = response["sessions"]?.arrayValue else {
                    throw failure("Antigravity did not return a session list.")
                }
                for row in rows {
                    guard let id = row["sessionId"]?.stringValue, !id.isEmpty,
                          seenIDs.insert(id).inserted else { continue }
                    let stamp = row["updatedAt"]?.stringValue ?? ""
                    let updated = isoDate.date(from: stamp) ?? plainDate.date(from: stamp)
                        ?? Date(timeIntervalSince1970: 0)
                    sessions.append(DiscoveredSession(
                        providerID: .antigravity, providerSessionID: id,
                        title: row["title"]?.stringValue ?? "Antigravity",
                        workingDirectory: row["cwd"]?.stringValue, modelID: nil,
                        createdAt: updated, updatedAt: updated, messages: []
                    ))
                }
                cursor = response["nextCursor"]?.stringValue
            } while cursor.map({ seenCursors.insert($0).inserted }) == true
            return sessions
        }
    }

    public static func history(
        on backend: any ExecutionBackend, sessionID: String, cwd: String, date: Date,
        provider: AgentProviderDescriptor = .antigravity
    ) async throws -> [Message] {
        try await read(on: backend, provider: provider, cwd: cwd) { process, input in
            let params: JSONValue = [
                "sessionId": .string(sessionID), "cwd": .string(cwd), "mcpServers": [],
            ]
            try await process.writeToStdin(frame(method: "session/load", id: 1, params: params))
            var items = [(Message.Origin, [ContentBlock])]()
            while let line = try await input.next() {
                try Task.checkCancellation()
                guard let value = decode(line) else { continue }
                if let result = try reply(value, id: 1, method: "session/load") {
                    _ = result
                    return items.enumerated().map { index, item in
                        Message(
                            origin: item.0, content: item.1,
                            createdAt: date.addingTimeInterval(Double(index - items.count) * 0.001),
                            timestampIsApproximate: true, providerID: .antigravity
                        )
                    }
                }
                if let (id, _) = serverRequest(value) {
                    try await refuseRequest(id, process: process)
                    continue
                }
                guard value["method"]?.stringValue == "session/update",
                      value["params"]?["sessionId"]?.stringValue == sessionID,
                      let update = value["params"]?["update"],
                      let content = update["content"] else { continue }
                let origin: Message.Origin
                switch update["sessionUpdate"]?.stringValue {
                case "user_message_chunk": origin = .user
                case "agent_message_chunk": origin = .agent
                default: continue
                }
                guard let block = historyContent(content) else { continue }
                if let last = items.indices.last, items[last].0 == origin {
                    if case .text(let next) = block, let tail = items[last].1.indices.last,
                       case .text(let previous) = items[last].1[tail] {
                        items[last].1[tail] = .text(previous + next)
                    } else {
                        items[last].1.append(block)
                    }
                } else {
                    items.append((origin, [block]))
                }
            }
            try Task.checkCancellation()
            throw failure("Antigravity disconnected while loading conversation history.")
        }
    }

    private static func historyContent(_ value: JSONValue) -> ContentBlock? {
        switch value["type"]?.stringValue {
        case "text":
            return value["text"]?.stringValue.map(ContentBlock.text)
        case "image":
            guard let encoded = value["data"]?.stringValue, let bytes = Data(base64Encoded: encoded),
                  let type = value["mimeType"]?.stringValue else { return nil }
            return .image(ImageAttachment(data: bytes, mediaType: type))
        default:
            return nil
        }
    }

    static func turn(
        process: any ExecutionProcess, request turn: AgentTurnRequest, cwd: String,
        didOpen: @Sendable (String) async throws -> Void,
        delta: @Sendable (AgentEvent) async -> Void,
        permission: @Sendable (PermissionRequest) async -> PermissionResponse
    ) async throws -> (text: String, reason: TurnSummary.StopReason) {
        guard !turn.forkOnResume else {
            throw failure("Antigravity does not support forking a conversation in Skynet.")
        }
        var input = process.stdoutLines.makeAsyncIterator()
        let capabilities = try await initialize(process, input: &input)
        var fields: [String: JSONValue] = ["cwd": .string(cwd), "mcpServers": []]
        let method: String
        if let token = turn.resumeToken {
            if capabilities["sessionCapabilities"]?["resume"]?.objectValue != nil {
                method = "session/resume"
            } else if capabilities["loadSession"]?.boolValue == true {
                // Loading restores the same provider conversation. request()
                // skips its replay so old messages aren't emitted as new output.
                method = "session/load"
            } else {
                throw failure("Antigravity ACP does not support reopening this conversation.")
            }
            fields["sessionId"] = .string(token)
        } else {
            method = "session/new"
        }
        let session = try await request(method, id: 1, params: .object(fields), process: process, input: &input)
        guard let id = turn.resumeToken ?? session["sessionId"]?.stringValue, !id.isEmpty,
              session["sessionId"]?.stringValue.map({ $0 == id }) ?? true else {
            throw failure("Antigravity did not open the expected conversation.")
        }
        try await didOpen(id)
        try Task.checkCancellation()

        if let model = turn.modelID,
           let config = session["configOptions"]?.arrayValue?.first(where: {
               $0["category"]?.stringValue == "model"
           }), let option = config["id"]?.stringValue {
            _ = try await request(
                "session/set_config_option", id: 2,
                params: ["sessionId": .string(id), "configId": .string(option), "value": .string(model.rawValue)],
                process: process, input: &input
            )
        }

        var prompt: [JSONValue] = turn.prompt.isEmpty ? [] : [["type": "text", "text": .string(turn.prompt)]]
        for attachment in turn.attachments {
            guard case .inline(let data, let mimeType) = attachment.payload else {
                throw failure("The image could not be loaded for Antigravity.")
            }
            prompt.append(["type": "image", "mimeType": .string(mimeType), "data": .string(data.base64EncodedString())])
        }
        try Task.checkCancellation()
        try await process.writeToStdin(frame(
            method: "session/prompt", id: 3, params: ["sessionId": .string(id), "prompt": .array(prompt)]
        ))
        var answer = ""
        while let line = try await input.next() {
            try Task.checkCancellation()
            guard let value = decode(line) else { continue }
            if let result = try reply(value, id: 3, method: "session/prompt") {
                guard let stopReason = result["stopReason"]?.stringValue, !stopReason.isEmpty else {
                    throw failure("Antigravity did not report how the prompt ended.")
                }
                let reason: TurnSummary.StopReason
                switch stopReason {
                case "end_turn": reason = .completed
                case "cancelled": reason = .cancelled
                default: reason = .stopped
                }
                return (answer, reason)
            }
            if let (requestID, requestMethod) = serverRequest(value) {
                let params = value["params"]
                if requestMethod == "session/request_permission", params?["sessionId"]?.stringValue == id {
                    let tool = params?["toolCall"]
                    let title = tool?["title"]?.stringValue ?? "Antigravity tool"
                    let ask = PermissionRequest(
                        id: UUID().uuidString, sessionID: turn.sessionID,
                        toolName: tool?["kind"]?.stringValue ?? "other",
                        input: tool?["rawInput"] ?? .null, summary: title
                    )
                    let response = await permission(ask)
                    if Task.isCancelled {
                        try? await process.writeToStdin(encode([
                            "jsonrpc": "2.0", "id": requestID, "result": ["outcome": ["outcome": "cancelled"]],
                        ]))
                    }
                    try Task.checkCancellation()
                    let options = params?["options"]?.arrayValue ?? []
                    let kind = approves(ask, response: response) ? "allow_once" : "reject_once"
                    let selection = options.first { $0["kind"]?.stringValue == kind }?["optionId"]?.stringValue
                    let outcome: JSONValue = selection.map { ["outcome": "selected", "optionId": .string($0)] }
                        ?? ["outcome": "cancelled"]
                    try await process.writeToStdin(encode(
                        ["jsonrpc": "2.0", "id": requestID, "result": ["outcome": outcome]]
                    ))
                } else {
                    try await refuseRequest(requestID, process: process)
                }
                continue
            }
            guard value["method"]?.stringValue == "session/update",
                  value["params"]?["sessionId"]?.stringValue == id,
                  let update = value["params"]?["update"] else { continue }
            let text = update["content"]?["text"]?.stringValue ?? ""
            switch update["sessionUpdate"]?.stringValue {
            case "agent_message_chunk":
                answer += text
                if !text.isEmpty { await delta(.textDelta(text)) }
            case "agent_thought_chunk":
                if !text.isEmpty { await delta(.thinkingDelta(text)) }
            default: break
            }
        }
        try Task.checkCancellation()
        throw failure("Antigravity disconnected before replying.")
    }

    static func approves(_ request: PermissionRequest, response: PermissionResponse) -> Bool {
        // ACP cannot rewrite tool input. A response approving only a modified
        // operation cannot authorize the original one.
        response.requestID == request.id && response.decision != .deny
            && (response.updatedInput == nil || response.updatedInput == request.input)
    }

    static func cancel(sessionID: String, process: any ExecutionProcess) async {
        try? await process.writeToStdin(encode([
            "jsonrpc": "2.0", "method": "session/cancel", "params": ["sessionId": .string(sessionID)],
        ]))
    }

    private typealias Reader = AsyncThrowingStream<String, Error>.Iterator

    private static func read<Value: Sendable>(
        on backend: any ExecutionBackend, provider: AgentProviderDescriptor, cwd: String? = nil,
        body: @escaping @Sendable (any ExecutionProcess, inout Reader) async throws -> Value
    ) async throws -> Value {
        try PlatformExecutionPolicy.current.assertCanLaunch(on: backend, operation: "Reading Antigravity sessions")
        let process = try await launch(on: backend, provider: provider, cwd: cwd)
        return try await withThrowingTaskGroup(of: Value?.self) { group in
            group.addTask {
                var input = process.stdoutLines.makeAsyncIterator()
                _ = try await initialize(process, input: &input)
                return try await body(process, &input)
            }
            group.addTask {
                for try await _ in process.stderrLines {}
                return nil
            }
            group.addTask {
                try await Task.sleep(for: .seconds(15))
                throw failure("Antigravity session lookup timed out.")
            }
            do {
                while let result = try await group.next() {
                    guard let result else { continue }
                    group.cancelAll()
                    await process.terminate()
                    return result
                }
                throw failure("Antigravity session lookup did not return a result.")
            } catch {
                group.cancelAll()
                await process.terminate()
                throw error
            }
        }
    }

    private static func initialize(_ process: any ExecutionProcess, input: inout Reader) async throws -> JSONValue {
        let value = try await request(
            "initialize", id: 0,
            params: ["protocolVersion": 1, "clientCapabilities": [:], "clientInfo": ["name": "Skynet"]],
            process: process, input: &input
        )
        guard value["protocolVersion"]?.intValue == 1 else {
            throw failure("Antigravity did not negotiate ACP version 1.")
        }
        return value["agentCapabilities"] ?? [:]
    }

    private static func request(
        _ method: String, id: Int, params: JSONValue, process: any ExecutionProcess, input: inout Reader
    ) async throws -> JSONValue {
        try Task.checkCancellation()
        try await process.writeToStdin(frame(method: method, id: id, params: params))
        while let line = try await input.next() {
            try Task.checkCancellation()
            guard let value = decode(line) else { continue }
            if let result = try reply(value, id: id, method: method) { return result }
            if let (requestID, _) = serverRequest(value) {
                try await refuseRequest(requestID, process: process)
            }
        }
        try Task.checkCancellation()
        throw failure("Antigravity disconnected during \(method).")
    }

    private static func reply(_ value: JSONValue, id: Int, method: String) throws -> JSONValue? {
        guard value["method"] == nil, value["id"]?.intValue == id else { return nil }
        if let error = value["error"] {
            if error["code"]?.intValue == -32000 {
                throw failure("Antigravity requires sign-in on this machine. Run agy acp --login.")
            }
            let message = error["message"]?.stringValue ?? "Unknown error"
            throw failure("Antigravity \(method): \(String(message.prefix(400)))")
        }
        guard let result = value["result"] else { throw failure("Antigravity \(method) returned no result.") }
        return result
    }

    private static func serverRequest(_ value: JSONValue) -> (JSONValue, String)? {
        guard let id = value["id"], id != .null, let method = value["method"]?.stringValue else { return nil }
        return (id, method)
    }

    private static func refuseRequest(_ id: JSONValue, process: any ExecutionProcess) async throws {
        try await process.writeToStdin(encode([
            "jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Not supported by this client"],
        ]))
    }

    private static func frame(method: String, id: Int, params: JSONValue) throws -> Data {
        try encode(["jsonrpc": "2.0", "method": .string(method), "id": .number(String(id)), "params": params])
    }

    private static func encode(_ value: JSONValue) throws -> Data {
        var data = try JSONEncoder().encode(value)
        data.append(0x0A)
        return data
    }

    private static func decode(_ line: String) -> JSONValue? {
        try? JSONDecoder().decode(JSONValue.self, from: Data(line.utf8))
    }

    private static func failure(_ reason: String) -> SkynetError { .executionFailed(reason: reason) }
}
