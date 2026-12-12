import AppKit
import SkynetCore
import SwiftUI

/// Hapi-style read-only project browser. All paths come from the selected
/// project/session and are resolved on the session's own machine.
struct SessionFilesView: View {
    let session: SessionRecord
    let rootPath: String
    let onReference: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var tab: Tab
    @State private var directory: String
    @State private var entries: [FileEntry] = []
    @State private var selected: FileEntry?
    @State private var preview: Data?
    @State private var diff: String?
    @State private var entriesRequestID = UUID()
    @State private var previewRequestID = UUID()
    @State private var search = ""
    @State private var sort: Sort = .name
    @State private var isLoading = false
    @State private var isLoadingPreview = false
    @State private var errorMessage: String?

    enum Tab: String, CaseIterable { case changes = "Changes", directories = "Directories" }
    private enum Sort: String, CaseIterable { case name = "Name", modified = "Modified", size = "Size" }

    init(
        session: SessionRecord,
        rootPath: String,
        initialTab: Tab = .changes,
        onReference: @escaping (String) -> Void
    ) {
        self.session = session
        self.rootPath = rootPath
        self.onReference = onReference
        _tab = State(initialValue: initialTab)
        _directory = State(initialValue: rootPath)
    }

    private var browser: SessionFileBrowser {
        SessionFileBrowser(root: rootPath, backendID: session.backendID)
    }

    private var visibleEntries: [FileEntry] {
        let filtered = entries.filter {
            search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)
        }
        return filtered.sorted { left, right in
            if left.isDirectory != right.isDirectory { return left.isDirectory }
            switch sort {
            case .name: return left.name.localizedStandardCompare(right.name) == .orderedAscending
            case .modified:
                return (left.modifiedAt ?? .distantPast) > (right.modifiedAt ?? .distantPast)
            case .size: return (left.size ?? 0) > (right.size ?? 0)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Files", systemImage: "folder")
                    .font(.headline)
                Spacer()
                Button("Close") { dismiss() }
            }
            .padding(12)
            Divider()
            HSplitView {
                VStack(spacing: 8) {
                    Picker("Files", selection: $tab) {
                        ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    HStack {
                        if tab == .directories {
                            Button {
                                let parent = URL(fileURLWithPath: directory).deletingLastPathComponent().path
                                if parent == rootPath || parent.hasPrefix(rootPath + "/") {
                                    directory = parent
                                }
                            } label: { Image(systemName: "chevron.left") }
                                .disabled(directory == rootPath)
                                .help("Parent folder")
                        }
                        TextField("Search files", text: $search)
                            .textFieldStyle(.roundedBorder)
                        Menu {
                            ForEach(Sort.allCases, id: \.self) { option in
                                Button(option.rawValue) { sort = option }
                            }
                        } label: { Image(systemName: "line.3.horizontal.decrease") }
                            .help("Sort files")
                        Button { loadEntries() } label: { Image(systemName: "arrow.clockwise") }
                            .help("Refresh files")
                    }
                    if tab == .directories {
                        Text("." + String(directory.dropFirst(rootPath.count)))
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if isLoading { ProgressView().controlSize(.small) }
                    if let errorMessage {
                        Text(errorMessage).font(.caption).foregroundStyle(.red)
                    }
                    List(visibleEntries) { entry in
                        Button {
                            if entry.isDirectory {
                                directory = entry.path
                                tab = .directories
                            } else {
                                selected = entry
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: entry.isDirectory ? "folder" : "doc")
                                    .foregroundStyle(entry.isDirectory ? .blue : .secondary)
                                Text(entry.name).lineLimit(1)
                                Spacer(minLength: 0)
                                if let status = entry.gitStatus {
                                    Text(status).font(.caption.monospaced().bold())
                                        .foregroundStyle(status == "??" ? .green : .orange)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 2)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(selected?.path == entry.path ? Color.accentColor.opacity(0.18) : .clear)
                    }
                    .listStyle(.inset)
                }
                .padding(12)
                .frame(minWidth: 300, idealWidth: 360)

                VStack(spacing: 0) {
                    if let selected {
                        HStack {
                            Text(selected.name).font(.headline).lineLimit(1)
                            Spacer()
                            if !selected.isDirectory {
                                Button("Reference") {
                                    onReference(selected.path)
                                    dismiss()
                                }
                                .help("Insert this file path into the composer")
                                Button("Copy path") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(selected.path, forType: .string)
                                }
                            }
                        }
                        .padding(12)
                        Divider()
                        if selected.isDirectory {
                            ContentUnavailableView("Folder", systemImage: "folder")
                            Button("Open folder") { directory = selected.path; tab = .directories }
                                .padding()
                        } else if let preview {
                            filePreview(preview, path: selected.path)
                        } else if isLoadingPreview {
                            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    } else {
                        ContentUnavailableView("Select a file", systemImage: "doc.text.magnifyingglass")
                    }
                }
                .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 820, minHeight: 560)
        .onAppear { loadEntries() }
        .onChange(of: [tab.rawValue, directory]) { _, _ in
            selected = nil
            entries = []
            loadEntries()
        }
        .onChange(of: selected) { _, entry in loadPreview(entry) }
    }

    @ViewBuilder
    private func filePreview(_ data: Data, path: String) -> some View {
        if ["png", "jpg", "jpeg", "gif", "webp", "tiff"].contains(URL(fileURLWithPath: path).pathExtension.lowercased()),
           let image = NSImage(data: data) {
            ScrollView([.horizontal, .vertical]) {
                Image(nsImage: image).resizable().scaledToFit().padding(20)
            }
        } else if let text = String(data: data, encoding: .utf8), !text.contains("\0") {
            FileTextPreview(text: text, diff: diff)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView("Binary file", systemImage: "doc")
        }
    }

    private func loadEntries() {
        let requestID = UUID()
        entriesRequestID = requestID
        isLoading = true
        errorMessage = nil
        let browser = browser
        let currentTab = tab
        let currentDirectory = directory
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result {
                    try currentTab == .changes
                        ? browser.changes() : browser.entries(in: currentDirectory)
                }
            }.value
            guard entriesRequestID == requestID,
                  tab == currentTab, directory == currentDirectory else { return }
            do {
                entries = try result.get()
            } catch {
                if currentTab == .changes,
                   error.localizedDescription.contains("not a git repository") {
                    tab = .directories
                } else {
                    errorMessage = error.localizedDescription
                }
            }
            isLoading = false
        }
    }

    private func loadPreview(_ entry: FileEntry?) {
        let requestID = UUID()
        previewRequestID = requestID
        preview = nil
        diff = nil
        errorMessage = nil
        isLoadingPreview = false
        guard let entry, !entry.isDirectory else { return }
        isLoadingPreview = true
        let browser = browser
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { (try browser.readFile(entry.path), try? browser.diff(for: entry.path)) }
            }.value
            guard previewRequestID == requestID, selected?.path == entry.path else { return }
            isLoadingPreview = false
            do {
                let (data, patch) = try result.get()
                preview = data
                diff = patch
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

/// Keep file contents in a bounded native viewport, rather than asking SwiftUI
/// to measure one selectable Text spanning the entire document on every layout.
private struct FileTextPreview: NSViewRepresentable {
    let text: String
    let diff: String?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false

        let view = NSTextView(frame: .zero)
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = false
        view.drawsBackground = false
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.minSize = .zero
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.textContainerInset = NSSize(width: 16, height: 16)
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        view.layoutManager?.allowsNonContiguousLayout = true
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard context.coordinator.text != text || context.coordinator.diff != diff,
              let view = scroll.documentView as? NSTextView else { return }
        context.coordinator.text = text
        context.coordinator.diff = diff

        let contents = NSMutableAttributedString(string: "")
        if let diff, !diff.isEmpty {
            contents.append(NSAttributedString(string: "Changes\n\n", attributes: [
                .font: NSFont.boldSystemFont(ofSize: 14), .foregroundColor: NSColor.textColor
            ]))
            // Keep one extra element to detect truncation without splitting the whole diff.
            let lines = diff.split(separator: "\n", maxSplits: 500, omittingEmptySubsequences: false)
            for line in lines.prefix(500) {
                let color: NSColor = line.hasPrefix("+") ? .systemGreen
                    : line.hasPrefix("-") ? .systemRed : .secondaryLabelColor
                contents.append(NSAttributedString(string: String(line) + "\n", attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
                    .foregroundColor: color
                ]))
            }
            if lines.count > 500 {
                contents.append(NSAttributedString(string: "Diff preview truncated after 500 lines\n", attributes: [
                    .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor
                ]))
            }
            contents.append(NSAttributedString(string: "\n"))
        }
        contents.append(NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 14, weight: .regular),
            .foregroundColor: NSColor.textColor
        ]))
        view.textStorage?.setAttributedString(contents)
        view.scrollRangeToVisible(NSRange(location: 0, length: 0))
    }

    final class Coordinator {
        var text: String?
        var diff: String?
    }
}

private struct FileEntry: Hashable, Identifiable, Sendable {
    let path: String
    let isDirectory: Bool
    var gitStatus: String? = nil
    var size: Int64? = nil
    var modifiedAt: Date? = nil
    var id: String { path }
    var name: String { URL(fileURLWithPath: path).lastPathComponent }
}

private struct SessionFileBrowser: Sendable {
    let root: String
    let backendID: BackendID?
    private var host: String? {
        guard let id = backendID?.rawValue, id.hasPrefix("ssh:") else { return nil }
        return String(id.dropFirst("ssh:".count))
    }

    func entries(in directory: String) throws -> [FileEntry] {
        guard isInsideRoot(directory) else { throw BrowserError.invalidPath }
        if let host {
            let command = remoteFileCommand(directory, listing: true)
            return try run("/usr/bin/ssh", sshArguments(host: host, command: command))
                .split(separator: 0).prefix(2_000).compactMap { item in
                    guard let kind = item.first,
                          let path = String(data: item.dropFirst(), encoding: .utf8),
                          isInsideRoot(path) else { return nil }
                    return FileEntry(path: path, isDirectory: kind == UInt8(ascii: "D"))
                }
        }
        let directoryURL = URL(fileURLWithPath: directory)
        return try FileManager.default.contentsOfDirectory(
            at: directoryURL.resolvingSymlinksInPath(),
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        ).prefix(2_000).map { childURL in
            // Keep the displayed/parent path under the user's directory alias,
            // but follow valid in-project links when determining file kind.
            let url = directoryURL.appendingPathComponent(childURL.lastPathComponent)
            let metadataURL = isInsideRoot(url.path) ? url.resolvingSymlinksInPath() : url
            let values = try metadataURL.resourceValues(forKeys: [
                .isDirectoryKey, .fileSizeKey, .contentModificationDateKey
            ])
            return FileEntry(
                path: url.path, isDirectory: values.isDirectory ?? false,
                size: values.fileSize.map(Int64.init), modifiedAt: values.contentModificationDate
            )
        }
    }

    func changes() throws -> [FileEntry] {
        let data = try git(["status", "--porcelain=v1", "-z"])
        let pieces = data.split(separator: 0)
        var result: [FileEntry] = []
        var index = 0
        while index < pieces.count, result.count < 2_000 {
            let piece = pieces[index]
            index += 1
            guard piece.count >= 4,
                  let status = String(data: piece.prefix(2), encoding: .utf8),
                  let relative = String(data: piece.dropFirst(3), encoding: .utf8) else { continue }
            let path = URL(fileURLWithPath: root).appendingPathComponent(relative).standardizedFileURL.path
            if isInsideRoot(path) {
                var isDirectory = relative.hasSuffix("/")
                if host == nil {
                    var directoryFlag: ObjCBool = false
                    _ = FileManager.default.fileExists(atPath: path, isDirectory: &directoryFlag)
                    isDirectory = directoryFlag.boolValue
                }
                result.append(FileEntry(path: path, isDirectory: isDirectory, gitStatus: status))
            }
            if status.contains("R") || status.contains("C") { index += 1 }
        }
        return result
    }

    func readFile(_ path: String) throws -> Data {
        guard isInsideRoot(path) else { throw BrowserError.invalidPath }
        let maxBytes = Self.previewLimit + 1
        let data: Data
        if let host {
            let command = remoteFileCommand(path, listing: false)
            data = try run("/usr/bin/ssh", sshArguments(host: host, command: command))
        } else {
            let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                throw BrowserError.commandFailed("Only regular files can be previewed.")
            }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            data = try handle.read(upToCount: maxBytes) ?? Data()
        }
        guard data.count < maxBytes else { throw BrowserError.fileTooLarge }
        return data
    }

    private static let previewLimit = 2_000_000

    // Resolve links on the host that owns the files. Return each child using
    // the displayed directory alias so parent navigation stays in the project.
    private func remoteFileCommand(_ path: String, listing: Bool) -> String {
        let operation = listing ? """
            [ -d "$target" ] || exit 1
            for f in "$target"/* "$target"/.[!.]* "$target"/..?*; do
                [ -e "$f" ] || [ -L "$f" ] || continue
                if [ -d "$f" ]; then kind=D; else kind=F; fi
                printf '%s%s/%s\\0' "$kind" "${2%/}" "${f##*/}"
            done
            """ : """
            [ -f "$target" ] || { echo 'Only regular files can be previewed.' >&2; exit 1; }
            head -c \(Self.previewLimit + 1) "$target"
            """
        let script = """
            root=$(realpath "$1") || exit 1
            target=$(realpath "$2") || exit 1
            case "$target" in
                "$root"|"${root%/}"/*) ;;
                *) echo 'File is outside this project.' >&2; exit 1 ;;
            esac
            \(operation)
            """
        return "sh -c " + [script, "sh", root, path].map(SSHBackend.shellQuote).joined(separator: " ")
    }

    func diff(for path: String) throws -> String {
        guard isInsideRoot(path) else { throw BrowserError.invalidPath }
        let relative = String(path.dropFirst(root.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return String(decoding: try git(["--literal-pathspecs", "diff", "HEAD", "--", relative]), as: UTF8.self)
    }

    private func git(_ arguments: [String]) throws -> Data {
        if let host {
            let command = "cd \(SSHBackend.shellQuote(root)) && git "
                + arguments.map(SSHBackend.shellQuote).joined(separator: " ")
            return try run("/usr/bin/ssh", sshArguments(host: host, command: command))
        }
        return try run("/usr/bin/git", ["-C", root] + arguments)
    }

    private func sshArguments(host: String, command: String) -> [String] {
        ["-oBatchMode=yes", "-oConnectTimeout=5"]
            + SSHBackend.connectionReuseOptions + ["--", host, command]
    }

    private func isInsideRoot(_ path: String) -> Bool {
        let rootURL = URL(fileURLWithPath: root).standardizedFileURL
        let pathURL = URL(fileURLWithPath: path).standardizedFileURL
        let normalizedRoot = host == nil ? rootURL.resolvingSymlinksInPath().path : rootURL.path
        let normalizedPath = host == nil ? pathURL.resolvingSymlinksInPath().path : pathURL.path
        return normalizedPath == normalizedRoot || normalizedPath.hasPrefix(normalizedRoot == "/" ? "/" : normalizedRoot + "/")
    }

    private func run(_ executable: String, _ arguments: [String]) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let output = Pipe()
        let error = Pipe()
        process.standardOutput = output
        process.standardError = error
        try process.run()
        // Drain both pipes concurrently: a child can fill stderr before it
        // closes stdout, otherwise each side waits for the other indefinitely.
        let diagnostics = ProcessDiagnosticsReader(
            handle: error.fileHandleForReading, maximumBytes: 64 * 1024
        )
        defer {
            if process.isRunning {
                process.terminate()
                process.waitUntilExit()
            }
            _ = try? diagnostics.finish()
        }
        var data = Data()
        while let chunk = try output.fileHandleForReading.read(upToCount: 64 * 1024),
              !chunk.isEmpty {
            guard data.count + chunk.count <= 4_000_000 else {
                throw BrowserError.fileTooLarge
            }
            data.append(chunk)
        }
        let diagnostic = try diagnostics.finish()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw BrowserError.commandFailed(String(decoding: diagnostic, as: UTF8.self))
        }
        return data
    }
}

private enum BrowserError: LocalizedError {
    case invalidPath, fileTooLarge, commandFailed(String)
    var errorDescription: String? {
        switch self {
        case .invalidPath: "File is outside this project."
        case .fileTooLarge: "File is larger than the 2 MB preview limit."
        case .commandFailed(let message): message.isEmpty ? "File command failed." : message
        }
    }
}
