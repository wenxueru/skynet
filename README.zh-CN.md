<p align="center">
  <img src="Apps/macOS/Skynet/Assets.xcassets/AppIcon.appiconset/AppIcon-256.png" width="88" alt="Skynet 应用图标">
</p>

<h1 align="center">Skynet</h1>

<p align="center"><a href="README.md">English</a> · 简体中文</p>

<p align="center">
  <strong>为编程 Agent 做的原生工作区。</strong><br>
  在 Mac 上使用 Codex、Claude Code 和 Antigravity CLI，也可以通过配对的 iPhone 或 iPad 继续跟进。
</p>

<p align="center">
  <a href="#演示">演示</a> ·
  <a href="#功能">功能</a> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="docs/architecture.md">架构</a>
</p>

<p align="center"><code>macOS 14+</code> &nbsp; <code>iOS 18+</code> &nbsp; <code>SwiftUI</code> &nbsp; <code>本机 + SSH</code></p>

![Skynet 工作区，包含项目、会话、工具执行详情和原生输入框](docs/assets/workspace.png)

在 Skynet 中浏览项目和会话、排队发送后续消息，或打开文件和终端。CLI 可以运行在 Mac 或 SSH 主机上。配对之后，可以在手机上查看进展和处理审批。

## 演示

### Mac

![Mac 演示，包含对话、排队消息、Steer 和排序操作](docs/assets/workflow.gif)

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

各 Provider 支持的功能有所不同。Codex 的侧聊使用原生侧聊接口，Claude 的辅助对话通过 CLI 运行。

## 快速开始

需要 macOS 14 或更高版本，并安装且登录 Codex、Claude Code 或 Antigravity CLI。构建需要 Xcode 26 或更高版本。自定义 CLI 路径可在 **Settings** 中配置。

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

添加项目或打开已发现的会话，选择 Provider，再发送消息。运行期间可以排队发送后续消息，也可以通过右上角的按钮打开工具面板。

使用 SSH 会话前，在 Mac 上配置主机别名，并在对应主机安装和登录 Provider CLI。

Skynet 通过 [Antigravity 的 Agent Client Protocol](https://antigravity.google/docs/ide/extensions/acp/) 列出、读取和续聊本机或 SSH 主机上的 CLI 会话。每台机器可用 `agy acp --login` 登录。已有的 Antigravity App 会话可通过 `/resume` 的 **Other** 标签[复制进 CLI](https://antigravity.google/docs/search/#find-past-conversations-1)。按 `Y` 导入后，副本使用自己的 CLI 会话 ID。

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

## 参考项目

- [HAPI](https://github.com/tiann/hapi)，CLI 编程 Agent 工作流与移动访问的参考项目。
- [Happy](https://github.com/slopus/happy)，Claude Code 与 Codex 移动访问的参考项目。
