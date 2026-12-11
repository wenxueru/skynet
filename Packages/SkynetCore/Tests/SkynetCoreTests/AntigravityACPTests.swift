import Foundation
import SkynetCore
import SkynetCoreDoubles
import Testing

@Suite("Antigravity ACP")
struct AntigravityACPTests {
    @Test(arguments: [true, false])
    func continuesTheSameConversationWithSupportedMethod(hasResume: Bool) async throws {
        let resume = hasResume ? "{}" : "null"
        let backend = ScriptedExecutionBackend(scripts: [.init(stdoutLines: [
            #"{"id":0,"result":{"protocolVersion":1,"agentCapabilities":{"loadSession":true,"sessionCapabilities":{"resume":\#(resume)}}}}"#,
            Self.messageChunk("previous answer"),
            #"{"id":1,"result":{}}"#,
            Self.messageChunk("new answer"),
            #"{"id":3,"result":{"stopReason":"end_turn"}}"#,
        ])])
        let session = try makeSession(backend, token: "existing")
        let events = try await collectEvents(try await session.send("follow-up"))
        let writes = try transcriptWrites(backend)

        #expect(writes.compactMap { $0["method"]?.stringValue }
                == ["initialize", hasResume ? "session/resume" : "session/load", "session/prompt"])
        #expect(writes[1]["params"]?["sessionId"] == "existing")
        #expect(writes[2]["params"]?["sessionId"] == "existing")
        #expect(events.compactMap(\.message).map(\.plainText) == ["follow-up", "new answer"])
        #expect(events.compactMap(\.turnCompleted).first?.stopReason == .completed)
        #expect(await session.record.providerResumeToken == "existing")
    }

    @Test func rejectedResumeNeverStartsAnotherConversation() async throws {
        let backend = ScriptedExecutionBackend(scripts: [.init(stdoutLines: [
            #"{"id":0,"result":{"protocolVersion":1,"agentCapabilities":{"loadSession":true,"sessionCapabilities":{"resume":{}}}}}"#,
            #"{"id":1,"error":{"code":-32002,"message":"Unknown session"}}"#,
        ])])
        let session = try makeSession(backend, token: "existing")
        let events = try await collectEvents(try await session.send("follow-up"))

        #expect(try transcriptWrites(backend).compactMap { $0["method"]?.stringValue }
                == ["initialize", "session/resume"])
        #expect(events.compactMap(\.turnFailed).count == 1)
        #expect(await session.record.providerResumeToken == "existing")
    }

    @Test(arguments: [PermissionRule.Effect.allow, .deny])
    func approvalUsesTheConfiguredPolicy(effect: PermissionRule.Effect) async throws {
        let backend = permissionBackend()
        let session = try makeSession(backend, permissions: PermissionPolicy(defaultEffect: effect))
        let events = try await collectEvents(try await session.send("fixture prompt"))
        let outcome = try transcriptWrites(backend).last?["result"]?["outcome"]

        #expect(outcome?["optionId"]?.stringValue == (effect == .allow ? "allow" : "reject"))
        #expect(events.compactMap(\.permissionRequest).isEmpty)
    }

    @Test func editingTheInputDoesNotApproveTheOriginalOperation() async throws {
        let backend = permissionBackend()
        let session = try makeSession(backend, responder: RewriteApproval())
        let events = try await collectEvents(try await session.send("fixture prompt"))

        #expect(try transcriptWrites(backend).last?["result"]?["outcome"]?["optionId"] == "reject")
        #expect(events.compactMap(\.permissionRequest).count == 1)
    }

    @Test(arguments: [true, false])
    func rejectedAlwaysApprovalIsNotRemembered(rewroteInput: Bool) async throws {
        let backend = permissionBackend(paths: ["original", "original"])
        let responder = ScriptedPermissionResponder(responses: [
            PermissionResponse(
                requestID: rewroteInput ? "" : "stale-request",
                decision: .allowAlways,
                updatedInput: rewroteInput ? ["path": "edited"] : nil
            ),
        ])
        let session = try makeSession(backend, responder: responder)
        _ = try await collectEvents(try await session.send("fixture prompt"))

        #expect(try approvalOptions(backend) == ["reject", "reject"])
        #expect(responder.requests.count == 2)
    }

    @Test func alwaysApprovalIsRememberedForTheSameOperationOnly() async throws {
        let backend = permissionBackend(paths: ["original", "different", "original"])
        let responder = ScriptedPermissionResponder(responses: [
            PermissionResponse(requestID: "", decision: .allowAlways),
        ])
        let session = try makeSession(backend, responder: responder)
        _ = try await collectEvents(try await session.send("fixture prompt"))

        #expect(try approvalOptions(backend) == ["allow", "reject", "allow"])
        #expect(responder.requests.map(\.primaryArgument) == ["original", "different"])
    }

    @Test func stopWhileWaitingForPromptOutputIsCancellation() async throws {
        let (promptSent, ready) = AsyncStream<Void>.makeStream()
        let backend = ScriptedExecutionBackend(scripts: [.init(onStdin: { data, process in
            let frame = try? JSONDecoder().decode(JSONValue.self, from: data)
            switch frame?["method"]?.stringValue {
            case "initialize":
                process.emitStdout(#"{"id":0,"result":{"protocolVersion":1}}"#)
            case "session/new":
                process.emitStdout(#"{"id":1,"result":{"sessionId":"existing"}}"#)
            case "session/prompt":
                ready.yield(())
                ready.finish()
            default:
                break
            }
        })])
        let session = try makeSession(backend)
        let stream = try await session.send("fixture prompt")
        for await _ in promptSent { break }
        await session.cancelActiveTurn()
        let events = try await collectEvents(stream)

        #expect(events.compactMap(\.turnCompleted).first?.stopReason == .cancelled)
        #expect(events.compactMap(\.turnFailed).isEmpty)
        #expect(await session.record.status == .idle)
        #expect(try transcriptWrites(backend).last?["method"] == "session/cancel")
        #expect(backend.launchedProcesses.first?.wasTerminated == true)
    }

    private func makeSession(
        _ backend: ScriptedExecutionBackend, token: String? = nil,
        permissions: PermissionPolicy = .askEverything, responder: (any PermissionResponder)? = nil
    ) throws -> AgentSession {
        try AgentSession(
            record: SessionRecord(providerID: .antigravity, workingDirectory: "/tmp", providerResumeToken: token),
            configuration: .init(
                provider: .antigravity, backend: backend, policy: .macOS,
                permissions: permissions, permissionResponder: responder
            )
        )
    }

    private func permissionBackend(paths: [String] = ["original"]) -> ScriptedExecutionBackend {
        let permissionRequests = paths.enumerated().map { index, path in
            #"{"method":"session/request_permission","id":"approval-\#(index)","params":{"sessionId":"existing","toolCall":{"kind":"read","rawInput":{"path":"\#(path)"}},"options":[{"kind":"allow_once","optionId":"allow"},{"kind":"reject_once","optionId":"reject"}]}}"#
        }
        return ScriptedExecutionBackend(scripts: [.init(stdoutLines: [
            #"{"id":0,"result":{"protocolVersion":1}}"#,
            #"{"id":1,"result":{"sessionId":"existing"}}"#,
        ] + permissionRequests + [
            #"{"id":3,"result":{"stopReason":"end_turn"}}"#,
        ])])
    }

    private func approvalOptions(_ backend: ScriptedExecutionBackend) throws -> [String] {
        try transcriptWrites(backend).compactMap { $0["result"]?["outcome"]?["optionId"]?.stringValue }
    }

    private func transcriptWrites(_ backend: ScriptedExecutionBackend) throws -> [JSONValue] {
        try (backend.launchedProcesses.first?.stdinWrites ?? []).map {
            try JSONDecoder().decode(JSONValue.self, from: $0)
        }
    }

    private static func messageChunk(_ text: String) -> String {
        #"{"method":"session/update","params":{"sessionId":"existing","update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"\#(text)"}}}}"#
    }

    private struct RewriteApproval: PermissionResponder {
        func decide(_ request: PermissionRequest) async -> PermissionResponse {
            PermissionResponse(
                requestID: request.id, decision: .allow, updatedInput: ["path": "edited"]
            )
        }
    }
}
