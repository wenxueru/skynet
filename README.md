<p align="center">
  <img src="Apps/macOS/Skynet/Assets.xcassets/AppIcon.appiconset/AppIcon-256.png" width="88" alt="Skynet app icon">
</p>

<h1 align="center">Skynet</h1>

<p align="center">English · <a href="README.zh-CN.md">简体中文</a></p>

<p align="center">
  <img src="Apps/macOS/Skynet/Assets.xcassets/ProviderCodex.imageset/codex.svg" width="20" height="20" align="absmiddle" alt=""> <strong>Codex</strong> &nbsp; · &nbsp;
  <img src="Apps/macOS/Skynet/Assets.xcassets/ProviderClaude.imageset/claude.svg" width="20" height="20" align="absmiddle" alt=""> <strong>Claude Code</strong> &nbsp; · &nbsp;
  <img src="Apps/macOS/Skynet/Assets.xcassets/ProviderAntigravity.imageset/antigravity.png" width="20" height="20" align="absmiddle" alt=""> <strong>Antigravity CLI</strong>
</p>

<p align="center">Browse and resume sessions from your Mac and SSH hosts in one sidebar.</p>

<p align="center">
  <a href="#demo">Demo</a> ·
  <a href="#what-you-can-do">Features</a> ·
  <a href="#quick-start">Quick start</a>
</p>

<p align="center"><code>macOS 14+</code> &nbsp; <code>iOS 18+</code> &nbsp; <code>SwiftUI</code> &nbsp; <code>Local + SSH</code></p>

![Skynet on Mac with an Antigravity conversation open and Codex and Claude Code sessions in the same sidebar](docs/assets/workspace.png)

Open a session to continue with the same agent on the machine where it started.
Switch between **Recent** and **Projects**, filter by machine, or press `⌘F` to search.
Pair an iPhone or iPad to follow progress and respond to approval requests.

## Demo

### Mac

![Mac demo showing an Antigravity session, queued follow-ups and the next response](docs/assets/workflow.gif)

**Read → queue → continue.** Keep follow-ups visible while a turn is running.
Use **Steer** when priorities change, or reorder the waiting messages.

### iPhone and iPad

<p align="center">
  <img src="docs/assets/ios-workflow.gif" width="360" alt="iOS demo: paired projects, a conversation and queued follow-ups">
</p>

**Pair → browse → follow up.** Read recent conversations, send text or images,
manage waiting prompts, stop a turn and answer approval requests.

> Demos use production SwiftUI views with sample data, not live provider execution.

## What you can do

On Mac:

| Keep context | Direct the work | Stay close to the code |
| --- | --- | --- |
| Group sessions by project and machine. Search with `⌘F` | Queue follow-ups, reorder them, or Steer | Open **Review**, **Files** and **Terminal** |
| Show cached sessions before refreshing | Review tool requests and stop the owning turn | Use the built-in **Browser** |
| Load older history without loading everything | See subagents and background activity | Ask a separate question with Codex **Side chat** |

The native composer supports per-session drafts, undo/redo, image attachments, skill
references and model controls. Schedule messages while the App is open, or export
conversations as JSON or Markdown.

Capabilities vary by provider. Codex supports native **Side chat**. Claude Code runs
auxiliary conversations through its CLI. Antigravity uses [ACP](https://antigravity.google/docs/ide/extensions/acp/)
to list, read and resume CLI sessions.

## Quick start

Skynet runs on macOS 14 or later. Building from source requires Xcode 26 or later.

### Build the macOS app

```sh
# Point this at your full Xcode installation, not Command Line Tools.
export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"

xcodebuild -project Skynet.xcodeproj \
  -scheme SkynetMac -configuration Release \
  -destination 'platform=macOS' -derivedDataPath DerivedData

open DerivedData/Build/Products/Release/Skynet.app
```

### Start working

Install and sign in to `codex`, `claude` or [`agy`](#antigravity-cli) on each machine where you plan to use it. **Settings → Agents** lists the built-in agents and lets you add Claude Code-compatible executables.

- **Local project** — In the sidebar, choose **… → Add Project…** and select a folder on your Mac.
- **SSH project** — Define a host alias in `~/.ssh/config` on your Mac. Verify the host key and make sure SSH can connect without prompting. Remote Codex and Claude Code history also requires `python3` on the host. If the project has no sessions yet, start one with the CLI in the remote project folder.

Choose **… → Refresh Machines and Sessions** next to **New session**. Open an existing conversation in the sidebar to resume it, or select a project and click **New session** to choose an agent.

Remote file browsing uses `realpath` on the SSH host. Disabling a machine in **Settings → SSH Connections** pauses its scheduled messages. Overdue messages can run when you enable it again.

### Antigravity CLI

Sign in through `agy` on the machine that runs Antigravity. With a personal Google Account, you can also [sign in from a terminal](https://antigravity.google/docs/ide/extensions/acp/#authentication) using `agy acp --login`, including over SSH.

- **Existing CLI session** — Refresh the sidebar and open the session to continue with the same ID.
- **Antigravity App conversation** — In `agy`, enter `/resume` and press `Tab` to switch to **Other**. Highlight the conversation, press `Enter`, then press `Y` to [import a copy](https://antigravity.google/docs/cli/commands/resume/#importing-from-the-antigravity-app). Refresh Skynet and open the copy. It has its own CLI session ID and a separate history.

### Connect your phone

The iOS client is available from source; build the **Skynet** scheme for iOS 18+.

1. On Mac, open **Settings → Mobile Access**, enable access and select projects to share.
2. In the iOS app, scan the invitation and enter the six-digit code shown on Mac.
3. Keep Skynet open and the Mac awake, with both devices on the same network or a private VPN.

The phone pairs with one Mac at a time; execution and permission policy stay on the Mac.
Mobile access is off by default. Share selected projects and revoke devices from Mac settings.

<details>
<summary>Development</summary>

From the repository root, with `DEVELOPER_DIR` set to your full Xcode installation:

```sh
swift test --package-path Packages/SkynetCore
xcodegen generate --spec project.yml  # regenerate after adding sources or changing build settings
zsh Demos/render-readme-demo.sh
# Choose an available iPhone simulator from `xcrun simctl list devices`.
zsh Demos/render-ios-demo.sh <simulator-UDID>
```

</details>

## Project map

| Target | Role |
| --- | --- |
| `SkynetMac` | Native macOS client with local/SSH CLI execution |
| `SkynetCore` | Shared provider, execution, transcript and persistence logic |
| `SkynetMobile` | Phone models, pairing credentials and encrypted relay protocol |
| `Skynet` | iOS/iPadOS client; delegates execution to a paired Mac |

See [Architecture](docs/architecture.en.md) for module boundaries and execution ownership.

## License

Skynet is licensed under the [Apache License 2.0](LICENSE). Bundled xterm.js components retain their [MIT license notices](Apps/macOS/Skynet/TerminalAssets).

## References

- [HAPI](https://github.com/tiann/hapi) — a reference project for CLI-backed coding-agent workflows and mobile access.
- [Happy](https://github.com/slopus/happy) — a reference project for mobile access to Claude Code and Codex.
