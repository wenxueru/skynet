import AppKit
import SwiftUI

/// Hidden-titlebar windows leave a native strip above SwiftUI's detail toolbar.
/// Handle only that strip; content controls keep their normal double-clicks.
private struct TitlebarDoubleClickObserver: NSViewRepresentable {
    func makeNSView(context: Context) -> ObserverView { ObserverView() }
    func updateNSView(_ view: ObserverView, context: Context) {}

    final class ObserverView: NSView {
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                guard let window = self?.window, event.window === window,
                      event.clickCount == 2,
                      event.locationInWindow.y > window.contentLayoutRect.maxY else { return event }
                for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                    if let button = window.standardWindowButton(kind),
                       button.convert(button.bounds, to: nil).insetBy(dx: -4, dy: -4)
                        .contains(event.locationInWindow) { return event }
                }
                window.performZoom(nil)
                // Consuming the second click prevents the native titlebar from
                // also zooming and immediately undoing this action.
                return nil
            }
        }

        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
    }
}

struct ContentView: View {
    @Bindable var model: AppModel
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var isSearchPresented = false
    @State private var sidebarRequest: SessionSidebarRequest?

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SessionSidebar(
                model: model,
                onSearch: openSearch,
                navigationRequest: $sidebarRequest
            )
            .navigationSplitViewColumnWidth(min: 232, ideal: 268, max: 352)
        } detail: {
            if model.selectedSession != nil {
                SessionDetailView(model: model)
            } else {
                ContentUnavailableView(
                    "Start a session",
                    systemImage: "bubble.left.and.text.bubble.right",
                    description: Text("Choose a project and an agent to start.")
                )
            }
        }
        .background(TitlebarDoubleClickObserver())
        .accessibilityHidden(isSearchPresented)
        .disabled(isSearchPresented)
        .overlay {
            if isSearchPresented {
                SkynetSearchPalette(
                    model: model,
                    onDismiss: { isSearchPresented = false },
                    onAction: { action in
                        columnVisibility = .all
                        sidebarRequest = SessionSidebarRequest(action: action)
                    }
                )
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let warning = model.connectivityWarning {
                Label(warning, systemImage: "wifi.exclamationmark")
                    .font(.callout)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(.orange.opacity(0.12))
                    .accessibilityLabel(warning)
            }
        }
        .alert("Skynet", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .focusedSceneValue(\.openSkynetSearch, openSearch)
    }

    private func openSearch() {
        isSearchPresented = true
    }
}

private struct OpenSkynetSearchKey: FocusedValueKey {
    typealias Value = () -> Void
}

private extension FocusedValues {
    var openSkynetSearch: (() -> Void)? {
        get { self[OpenSkynetSearchKey.self] }
        set { self[OpenSkynetSearchKey.self] = newValue }
    }
}

struct SkynetSearchCommands: Commands {
    @FocusedValue(\.openSkynetSearch) private var openSearch

    var body: some Commands {
        CommandGroup(after: .textEditing) {
            Button("Search Skynet") { openSearch?() }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(openSearch == nil)
        }
    }
}
