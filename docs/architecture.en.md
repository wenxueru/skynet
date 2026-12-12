# Architecture

[简体中文](architecture.md) · English · [Back to README](../README.md)

## Platforms and execution

- The macOS client runs provider CLIs through `LocalProcessBackend` and `SSHBackend`.
- The iOS client delegates execution to the paired Mac through `SkynetRelay` and queues outgoing messages while offline. `AppEnvironment.live` uses `NetworkSkynetRelay`. Executing requests requires pairing.
- `SkynetMobile` provides shared mobile models, pairing credentials, and bounded RPC over TLS. The Mac's `MobileHostController` forwards structured actions for authorized projects. `AppModel` tracks which session owns a turn, and a separate controller handles approvals.
- TLS-PSK and AES-GCM protect the transport. Each request also uses a revocable device token. The client polls session snapshots based on turn status. The Mac records dispatch IDs before sending so a retry cannot repeat a turn. An uncertain delivery stays pending for review. The mobile queue lasts for the lifetime of its view.
- `MobileSessionProjection` maps bounded transcript and session metadata. `MobileDispatchLedger` persists pending and accepted dispatches. Authorization and turn ownership stay with the host and application coordinator.
- `AgentSession` owns session execution, event normalization, and transcript persistence.

## How the sidebar finds and resumes sessions

`MacSessionDiscovery` collects sessions from the Mac and each enabled SSH host. `SessionDiscoveryRegistry` matches each record by **machine, provider and provider session ID**. Two hosts can report the same ID without merging their conversations.

| Agent | History source on the execution host | Resume path |
| --- | --- | --- |
| Codex | JSONL files in `~/.codex/sessions/` | `thread/resume` via app-server or `codex exec resume` |
| Claude Code | JSONL files in `~/.claude/projects/` | `claude --resume` with the session ID |
| Antigravity CLI | `agy acp` lists sessions with `session/list` and reads them with `session/load` | `session/resume` or `session/load`, depending on ACP capabilities |

An [Antigravity App import](../README.md#antigravity-cli) creates a new CLI session ID. Skynet resumes that copy.

## Codex responsibilities

| Type | Responsibility |
| --- | --- |
| `CodexThreadArchive`, `CodexThreadName`, `CodexThreadDelete`, `CodexThreadFork` | Thread management. Archive and delete check the native thread after a failed request. |
| `CodexModelDiscovery` | Model catalog decoding and pagination. |
| `CodexAppServerRPC` | One-shot RPC, ordered handshakes, cancellation, timeouts, and bounded, redacted diagnostics. |
| `CodexAdapter` and `CodexAppServerBridge` | The exec and app-server protocols. The bridge also encodes JSONL. |
| `CodexEventParsing` | Parses usage, tool output, and subagent status. |
| `CodexSideConversation` | Manages a separate connection, pending requests, and request generations for Side chat. |

Catalog queries and thread operations share the RPC implementation. Main turns, one-shot RPCs, and Side chat share protocol rules and each own their lifecycle and cancellation state.

## Claude Code responsibilities

`ClaudeCodeAdapter` uses `stream-json` for input and output, handles tool permission requests and adds `--fork-session` when branching from an existing conversation. Custom executables that speak the Claude Code protocol reuse this adapter.

## Antigravity responsibilities

- `AntigravityACP` connects to `agy acp` over standard input and output. Discovery, history reads, and prompt execution share the provider configuration. The local or SSH backend starts the process.
- Continuing a conversation uses its existing provider session ID. Skynet uses `session/resume` when the provider supports it and falls back to `session/load` when loading is available. Tool requests follow Skynet's approval policy.
- `session/load` replays the whole conversation with a 15-second read timeout. The UI and export formats mark or omit approximate timestamps. While offline, Skynet can display the turns it has recorded locally.

## macOS session UI

- `ContentView` composes the split view, session detail, and global search. It routes search actions to the sidebar.
- `SessionSidebar` in `Features/Sidebar` manages the session list, selection, and project actions. `SidebarControls` manages session creation, views, and machine filters.
- `SkynetSearchPalette` in `Features/Search` manages search scopes, results, and keyboard selection.
- `SessionDetailView` composes the header, tool panels, and approval UI.
- `SessionComposerView` handles completion, attachments, model controls and prompt submission. It binds to the shared draft and schedules saves as the user types.
- `SessionTranscriptView` renders history, pages through older messages, tracks scroll anchors, and follows new output. References are passed to the composer through a callback.
- `ComposerCatalog` resolves completion context and catalogs. Regression tests compile the production code directly.
- `ProviderModelDiscovery` serves the main composer and Side chat.

## Application coordination

- `AppModel` shares the selected session and its draft across windows. It switches text and attachments together, tracks turn ownership and advances queues. Scheduled dispatch skips disabled machines and missing providers without removing their pending messages.
- `SessionComposerStorage` stores each session's drafts, queues, and attachment blobs.
- `SessionPermissionController` owns the approval continuation, its session, and its generation.
- `SessionDiscoveryRegistry` resolves discovery identities and project membership and persists imports and history upgrades.
- `SessionLibraryQuery` filters and sorts records for the sidebar and search, including projections that avoid repeated full scans.
- `ComposerImageImport` detects image formats from bytes and converts images for the Mac composer and mobile prompts.
- `SessionTranscriptController` loads cached history first and manages pagination cursors and request generations. A stale request cannot overwrite a new selection.
- `SessionTurnExecutor` prepares turns, consumes events, and finishes subagent activity. It preserves the distinct completion and cancellation behavior of ordinary and scheduled turns. `AppModel` owns tasks and advances queues after success.
- `NetworkConnectivityMonitor` observes network changes and periodically probes SSH independently of history discovery. Unreachable hosts retain their cached data. Network availability and provider availability are tracked separately.

Views own presentation. The application coordinator and execution controllers own their respective lifecycles.
