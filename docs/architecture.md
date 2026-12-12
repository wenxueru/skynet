# 架构边界

简体中文 · [English](architecture.en.md) · [返回 README](../README.zh-CN.md)

## 平台与执行

- macOS 通过 LocalProcessBackend / SSHBackend 运行 CLI。
- iOS 不启动 CLI；通过 SkynetRelay 与 Mac 通信，离线保留发送队列。
  AppEnvironment.live 使用 NetworkSkynetRelay；未配对时不执行请求。
- SkynetMobile 共享移动端模型、配对凭据和有界 TLS RPC。Mac 的 MobileHostController
  只转发已授权项目的结构化操作；轮次 owner 由 AppModel 管理，审批由独立控制器管理。
  TLS-PSK / AES-GCM 保护传输，每个请求另校验可撤销设备令牌。会话快照按运行状态轮询，
  发送去重记录先持久化再执行；确认失败不自动重发。手机队列仅在当前界面生命周期保留。
  MobileSessionProjection 只做有界转录/元数据映射；MobileDispatchLedger 独立管理
  pending/accepted 持久化。控制器不承载转换细节，二者不接管授权或轮次状态机。
- AgentSession 拥有一次会话的执行、事件归一化和转录持久化。

## 侧栏如何发现和恢复会话

`MacSessionDiscovery` 从 Mac 和每台已启用的 SSH 主机收集会话。`SessionDiscoveryRegistry` 按**机器、Provider、原生会话 ID** 三项匹配记录。即使两台机器返回相同的会话 ID，侧栏也会分别保留。

| Agent | 执行机器上的历史来源 | 续聊方式 |
| --- | --- | --- |
| Codex | `~/.codex/sessions/` 下的 JSONL 文件 | 通过 app-server 调用 `thread/resume`，或运行 `codex exec resume` |
| Claude Code | `~/.claude/projects/` 下的 JSONL 文件 | 用 `claude --resume` 指定会话 ID |
| Antigravity CLI | 通过 `agy acp` 调用 `session/list` 列出会话，调用 `session/load` 读取历史 | 根据 ACP 支持的能力调用 `session/resume` 或 `session/load` |

[从 Antigravity App 导入会话](../README.zh-CN.md#antigravity-cli)会生成新的 CLI 会话 ID。Skynet 续聊的是这份副本。

## Codex 职责

| 类型 | 职责 |
| --- | --- |
| CodexThreadArchive / Name / Delete / Fork | 线程操作；Archive/Delete 处理失败后的原生状态核对 |
| CodexModelDiscovery | 模型目录解码与分页 |
| CodexAppServerRPC | 共享一次性 RPC、顺序握手、取消、超时及有界脱敏诊断 |
| CodexAdapter / CodexAppServerBridge | 分别处理 exec / app-server 协议；Bridge 提供 JSONL 编码 |
| CodexEventParsing | 共享纯解析：usage、工具输出和子 agent 状态，不启动进程或写持久化 |
| CodexSideConversation | 独立临时连接、待响应请求与代次保护；不修改主会话 |

目录查询与线程操作共用 RPC，不互相依赖。主轮次、一次性 RPC 和 Side chat
只共享稳定协议规则，不合并不同的生命周期、所有权或取消状态机。

## Claude Code 职责

`ClaudeCodeAdapter` 使用 `stream-json` 收发消息，处理工具权限请求，从已有会话创建分支时会附加 `--fork-session`。兼容 Claude Code 协议的自定义可执行文件也使用这个适配器。

## Antigravity 职责

- `AntigravityACP` 通过标准输入和输出连接 `agy acp`。会话发现、历史读取和运行轮次
  使用同一份 Provider 配置，标准的本机或 SSH 后端负责启动进程。
- 续聊使用原有会话 ID。Provider 支持时调用 `session/resume`，否则在支持会话加载时
  通过 `session/load` 恢复原会话。权限请求沿用 Skynet 的审批规则。
- 历史通过 `session/load` 一次完整回放，读取超时为 15 秒。界面和导出标记或省略近似时间，离线时可以查看
  Skynet 已在本机记录的消息。

## macOS 会话界面

- ContentView 组装分栏、会话详情和全局搜索，连接搜索动作与侧栏。
- Features/Sidebar 下的 SessionSidebar 管理会话列表、选择和项目操作。SidebarControls
  管理新建入口、视图和机器筛选。
- Features/Search 下的 SkynetSearchPalette 管理搜索范围、结果和键盘选择。
- SessionDetailView：标题、工具面板、审批呈现和页面组装。
- `SessionComposerView` 负责补全、附件、模型选择和提交消息。输入框绑定共享草稿，用户输入后延迟保存。
- SessionTranscriptView：历史渲染、分页、可见锚点、目录跳转和跟随最新消息。
  引用通过回调交给输入框，不读取编辑器状态。
- ComposerCatalog：补全上下文和目录解析；回归直接编译实际文件。
- ProviderModelDiscovery：主输入框与 Side chat 共用目录查询，不依赖会话视图。

## 应用协调

- `AppModel` 在窗口间共享当前会话和草稿，切换会话时同步切换文字和附件。它还负责管理轮次和推进队列。定时发送会跳过已停用的机器和缺失的 Agent，保留对应的待发消息。
- SessionComposerStorage：会话级草稿/队列 JSON 与附件 blob，不发送或注册定时轮次。
- SessionPermissionController：唯一审批 continuation、owner 与代次；不取消 provider 轮次。
- SessionDiscoveryRegistry：发现身份、项目归属、历史升级与导入持久化，不扫描网络或选择 UI。
- SessionLibraryQuery：列表过滤/排序的纯投影，避免按项目反复扫描全部会话。
- ComposerImageImport：字节判格式和真正的格式转换，主 composer 与手机输入复用。
- SessionTranscriptController：缓存优先加载、分页游标和请求代次；旧请求不能覆盖新选择。
- SessionTurnExecutor：单轮准备、事件消费和子 agent 活动收尾；普通发送与定时发送
  保留不同完成/取消语义，任务所有权和成功后队列推进仍由 AppModel 控制。
- NetworkConnectivityMonitor：系统网络路径变化与定期 SSH 轻量探测，独立于历史扫描；
  不可达只更新状态/提示，不清除缓存，也不把网络可用等同于 provider 服务可用。

局部视图不接管执行生命周期；不同取消状态机不为复用而合并。
