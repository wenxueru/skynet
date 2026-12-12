<p align="center">
  <img src="Apps/macOS/Skynet/Assets.xcassets/AppIcon.appiconset/AppIcon-256.png" width="88" alt="Skynet 应用图标">
</p>

<h1 align="center">Skynet</h1>

<p align="center"><a href="README.md">English</a> · 简体中文</p>

<p align="center">
  <img src="Apps/macOS/Skynet/Assets.xcassets/ProviderCodex.imageset/codex.svg" width="20" height="20" align="absmiddle" alt=""> <strong>Codex</strong> &nbsp; · &nbsp;
  <img src="Apps/macOS/Skynet/Assets.xcassets/ProviderClaude.imageset/claude.svg" width="20" height="20" align="absmiddle" alt=""> <strong>Claude Code</strong> &nbsp; · &nbsp;
  <img src="Apps/macOS/Skynet/Assets.xcassets/ProviderAntigravity.imageset/antigravity.png" width="20" height="20" align="absmiddle" alt=""> <strong>Antigravity CLI</strong>
</p>

<p align="center">在同一个侧栏里管理 Mac 本机和多台 SSH 主机上的会话。</p>

<p align="center">
  <a href="#演示">演示</a> ·
  <a href="#功能">功能</a> ·
  <a href="#快速开始">快速开始</a>
</p>

<p align="center"><code>macOS 14+</code> &nbsp; <code>iOS 18+</code> &nbsp; <code>SwiftUI</code> &nbsp; <code>本机 + SSH</code></p>

![Skynet 在 Mac 上打开 Antigravity 会话，同一侧栏还列出了 Codex 和 Claude Code 会话](docs/assets/workspace.png)

点开已有会话，就能在原来的机器上用同一个 Agent 继续工作。侧栏可切换 **Recent** 和 **Projects** 视图，也可以按机器筛选或按 `⌘F` 搜索。配对 iPhone 或 iPad 后，还能在移动端查看进度、处理审批。

## 演示

### Mac

![Mac 演示，在 Antigravity 会话中排队发送后续消息并查看回复](docs/assets/workflow.gif)

Agent 正在运行时，可以提前排队发送后续消息。优先级有变化时，使用 **Steer** 或重新排列队列。

### iPhone 和 iPad

<p align="center">
  <img src="docs/assets/ios-workflow.gif" width="360" alt="iOS 演示，包含已配对项目、对话和排队消息">
</p>

配对后，可以查看最近会话、发送文字和图片、管理队列、停止当前轮次以及处理审批。

> 演示使用应用中的 SwiftUI 界面和示例数据。

## 功能

| 管理会话 | 跟进任务 | 查看代码 |
| --- | --- | --- |
| 按项目和机器浏览会话，按 `⌘F` 搜索 | 排队、排序后续消息，或使用 **Steer** | 打开 **Review**、**Files** 和 **Terminal** |
| 先显示本地缓存，再刷新会话 | 审核工具请求，停止对应的轮次 | 使用内置 **Browser** |
| 按需加载更早的历史 | 查看子 Agent 和后台活动 | 用 Codex 的 **Side chat** 提出独立问题 |

输入框支持按会话保存草稿、撤销和重做、附加图片、引用技能和选择模型。Skynet 打开时可定时发送消息，也支持把会话导出为 JSON 或 Markdown。

三个 Agent 支持的功能有所不同。Codex 支持原生 **Side chat**，Claude Code 通过 CLI 运行辅助对话，Antigravity 通过 [ACP](https://antigravity.google/docs/ide/extensions/acp/) 列出、读取和续聊 CLI 会话。

## 快速开始

Skynet 需要 macOS 14 或更高版本。从源码构建需要 Xcode 26 或更高版本。

### 构建 macOS 应用

```sh
# 指向完整的 Xcode 安装目录。
export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"

xcodebuild -project Skynet.xcodeproj \
  -scheme SkynetMac -configuration Release \
  -destination 'platform=macOS' -derivedDataPath DerivedData

open DerivedData/Build/Products/Release/Skynet.app
```

### 开始使用

在每台要运行 Agent 的机器上安装并登录 `codex`、`claude` 或 [`agy`](#antigravity-cli)。在 **Settings → Agents** 中可以查看内置 Agent，也可以添加兼容 Claude Code 协议的可执行文件。

- **本机项目**可以通过侧栏的 **… → Add Project…** 添加，选择 Mac 上的项目文件夹即可。
- **SSH 项目**需要先在 Mac 的 `~/.ssh/config` 中配置主机别名，核对主机指纹并确认 SSH 可以免交互登录。读取远程 Codex 和 Claude Code 的历史还需要在远端安装 `python3`。如果项目还没有会话，先在远端项目目录用 CLI 创建一个。

点击 **New session** 旁的 **… → Refresh Machines and Sessions**。续聊时直接打开侧栏里的已有会话。要新建会话，先选中项目，再点击 **New session** 选择 Agent。

浏览远程文件需要 SSH 主机提供 `realpath`。在 **Settings → SSH Connections** 中停用机器会暂停该机器上的定时消息。重新启用后，已到期的消息可能立即发出。

### Antigravity CLI

在运行 Antigravity 的机器上打开 `agy` 登录。使用个人 Google 账号时，也可以运行 `agy acp --login` [从终端登录](https://antigravity.google/docs/ide/extensions/acp/#authentication)，通过 SSH 连接时同样适用。

- **已有 CLI 会话**可以直接续聊。刷新侧栏并打开会话，Skynet 会沿用原会话 ID。
- **Antigravity App 会话**需要先[导入副本](https://antigravity.google/docs/cli/commands/resume/#importing-from-the-antigravity-app)。在 `agy` 中输入 `/resume`，按 `Tab` 切到 **Other**，选中会话后按 `Enter`，再按 `Y` 确认。刷新 Skynet 后打开副本。副本有独立的 CLI 会话 ID，后续对话与 App 原会话分开保存。

### 连接手机

使用 **Skynet** scheme 构建 iOS 客户端，需要 iOS 18 或更高版本。

1. 在 Mac 打开 **Settings → Mobile Access**，启用移动访问并选择共享项目。
2. 在 iOS 应用中扫描邀请，输入 Mac 上显示的六位数验证码。
3. 保持 Skynet 运行并让 Mac 处于唤醒状态。两台设备需在同一网络或私有 VPN 上。

一部手机一次配对一台 Mac，执行和审批权限由 Mac 管理。移动访问默认关闭，可以在 Mac 的设置中调整共享项目或撤销设备。

<details>
<summary>开发与演示</summary>

在仓库根目录运行以下命令，并将 `DEVELOPER_DIR` 指向完整的 Xcode。

```sh
swift test --package-path Packages/SkynetCore
xcodegen generate --spec project.yml  # 添加源文件或调整构建配置后重新生成工程
zsh Demos/render-readme-demo.sh
# 用 xcrun simctl list devices 查看可用的 iPhone 模拟器。
zsh Demos/render-ios-demo.sh <simulator-UDID>
```

</details>

## 项目结构

| 目标 | 职责 |
| --- | --- |
| `SkynetMac` | 运行本机和 SSH CLI 的原生 macOS 客户端 |
| `SkynetCore` | 共享的 Provider、执行、转录和持久化逻辑 |
| `SkynetMobile` | 手机端模型、配对凭据和加密中继协议 |
| `Skynet` | iOS 和 iPadOS 客户端，将执行交给配对的 Mac |

模块边界和执行归属见[架构文档](docs/architecture.md)。

## 许可证

Skynet 采用 [Apache License 2.0](LICENSE)。随附的 xterm.js 组件保留其 [MIT 许可证声明](Apps/macOS/Skynet/TerminalAssets)。

## 参考项目

- [HAPI](https://github.com/tiann/hapi)，CLI 编程 Agent 工作流与移动访问的参考项目。
- [Happy](https://github.com/slopus/happy)，Claude Code 与 Codex 移动访问的参考项目。
