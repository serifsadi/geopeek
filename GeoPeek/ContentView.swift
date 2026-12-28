//
//  ContentView.swift
//  GeoPeek
//
//  Created by Şerif Şadi Şenkule on 28.02.2026.
//

import SwiftUI
import WebKit
import UniformTypeIdentifiers

// MARK: - Root view

@MainActor
struct ContentView: View {
    @Binding var fileURL: URL?
    @State private var isDragOver = false
    @State private var windowLoad = WindowLoad()

    var body: some View {
        ZStack {
            if let url = fileURL {
                MapView(fileURL: url, onInaccessible: { fileURL = nil })
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                WelcomeView(isDragOver: $isDragOver, onOpen: {
                    openDocument(into: $fileURL, load: windowLoad)
                }, onPaste: {
                    pasteGeoJSON(into: $fileURL, load: windowLoad)
                })
            }
        }
        .frame(minWidth: 640, minHeight: 500)
        .navigationTitle(windowTitle)
        .focusedSceneValue(\.fileURL, $fileURL)
        .focusedSceneValue(\.windowLoad, windowLoad)
        .toolbar {
            // Native macOS back button — only visible while a file is open.
            // QL/Preview has no toolbar, so this never appears there.
            if fileURL != nil {
                ToolbarItem(placement: .navigation) {
                    Button {
                        windowLoad.supersede()
                        fileURL = nil
                    } label: {
                        Label("Back", systemImage: "chevron.left")
                    }
                    .help("Close file")
                }
            }
        }
        // Accept dropped GeoJSON, JSON, KML, KMZ, and GPX files.
        .onDrop(of: [.fileURL], isTargeted: $isDragOver) { providers in
            guard let provider = providers.first else { return false }
            // NSURL (not URL) conforms to NSItemProviderReading on macOS
            let load = windowLoad
            let drop = load.beginDrop()
            _ = provider.loadObject(ofClass: NSURL.self) { (nsurl, _) in
                guard let url = nsurl as? URL, isSupportedDocument(url) else { return }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        // The URL arrives after the drop. A paste, another
                        // file, or Back since then is newer and stays.
                        // Dropping the file already on screen must not cancel a paste.
                        if load.applyDrop(drop, replacesFile: isDifferentFile(url, from: fileURL)) {
                            fileURL = url
                        }
                    }
                }
            }
            return true
        }
        .onChange(of: fileURL) { previous, _ in
            // The page keeps its own copy, so a paste that has left the
            // window is not needed on disk.
            if let previous { windowLoad.discardPaste(previous) }
        }
        .onDisappear {
            windowLoad.supersede()
            if let fileURL { windowLoad.discardPaste(fileURL) }
        }
    }

    // MARK: - Helpers

    private var windowTitle: String {
        guard let url = fileURL else { return "GeoPeek" }
        let name = url.lastPathComponent
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
            let formatted = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
            return "GeoPeek · \(name) (\(formatted))"
        }
        return "GeoPeek · \(name)"
    }

}

@MainActor
func openDocument(into fileURL: Binding<URL?>, load: WindowLoad) {
    let panel = NSOpenPanel()
    panel.canChooseFiles           = true
    panel.canChooseDirectories     = false
    panel.allowsMultipleSelection  = false
    panel.allowedContentTypes      = supportedContentTypes()
    panel.prompt = "Open"
    let editing = forwardEditingKeysToPanel()
    let response = panel.runModal()
    if let editing { NSEvent.removeMonitor(editing) }
    if response == .OK, let url = panel.url {
        // Opening the file already on screen must not cancel a paste.
        if isDifferentFile(url, from: fileURL.wrappedValue) {
            load.supersede()
        }
        fileURL.wrappedValue = url
    }
}

/// The Edit menu items are SwiftUI buttons, and SwiftUI does not run those
/// while a modal panel is up. They would still take ⌘V away from the panel's
/// search field, so the editing keys go to the panel before the menu.
@MainActor
private func forwardEditingKeysToPanel() -> Any? {
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
        guard event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command else { return event }
        let action: Selector
        switch event.charactersIgnoringModifiers {
        case "x": action = #selector(NSText.cut(_:))
        case "c": action = #selector(NSText.copy(_:))
        case "v": action = #selector(NSText.paste(_:))
        case "a": action = #selector(NSText.selectAll(_:))
        default: return event
        }
        return NSApp.sendAction(action, to: nil, from: nil) ? nil : event
    }
}

/// True when this URL is not the file already shown. Symlinks and
/// `..` forms of the same path count as the same file.
private func isDifferentFile(_ url: URL, from current: URL?) -> Bool {
    guard let current else { return true }
    return resolvedFilePath(url) != resolvedFilePath(current)
}

private func resolvedFilePath(_ url: URL) -> String {
    url.standardizedFileURL.resolvingSymlinksInPath().path
}

@MainActor
func pasteGeoJSON(into fileURL: Binding<URL?>, load: WindowLoad) {
    guard let string = NSPasteboard.general.string(forType: .string),
          !string.isEmpty else {
        showPasteError("The clipboard is empty or doesn't contain text.")
        return
    }
    guard let data = string.data(using: .utf8) else {
        showPasteError("Could not process clipboard data.")
        return
    }
    // Same ticket as other in-window loads. A later open or drop of a
    // different file, another paste, or Back wins; this paste must not set
    // the window afterwards. Closing the window cancels it too. A write
    // already started may finish, and that temporary file is then deleted.
    let ticket = load.begin()
    load.store(Task(priority: .userInitiated) {
        let written = await writePastedFile(data)
        guard load.canApply(ticket: ticket, isCancelled: Task.isCancelled) else {
            if case .file(let url)? = written {
                PastedFile.remove(url)
            }
            return
        }
        switch written {
        case .file(let url):
            load.notePaste(url)
            fileURL.wrappedValue = url
        case .failed:
            showPasteError("Could not process clipboard data.")
        case nil:
            break
        }
    })
}

/// Name and temporary file for one paste. `Pasted.geojson` when the clipboard
/// is GeoJSON, otherwise `Pasted.json`. Both the parse and the write run off
/// the main actor. A write already started may finish after cancellation;
/// the directory is removed and the file is not kept.
@concurrent
private func writePastedFile(_ data: Data) async -> PasteWrite? {
    if Task.isCancelled { return nil }
    let isGeoJSON = parseGeoJSON(data) != nil
    if Task.isCancelled { return nil }
    guard let url = try? PastedFile.write(data, isGeoJSON: isGeoJSON) else { return .failed }
    if Task.isCancelled {
        PastedFile.remove(url)
        return nil
    }
    return .file(url)
}

private enum PasteWrite: Sendable {
    case file(URL)
    case failed
}

/// One window's in-flight paste. Open, drop, another paste, and Back take
/// the ticket away so a late paste cannot replace that request.
@MainActor
final class WindowLoad {
    private var gate = FileLoadGate()
    private var task: Task<Void, Never>?
    /// Files this window pasted and has not removed yet. Only these are
    /// removed, so a temporary file another window opened is left alone.
    private var pastes: Set<URL> = []

    func beginDrop() -> UInt64 {
        gate.beginDrop()
    }

    func applyDrop(_ drop: UInt64, replacesFile: Bool) -> Bool {
        guard gate.applyDrop(drop, replacesFile: replacesFile) else { return false }
        if replacesFile { task?.cancel() }
        return true
    }

    func notePaste(_ url: URL) {
        pastes.insert(url)
    }

    func discardPaste(_ url: URL) {
        guard pastes.remove(url) != nil else { return }
        PastedFile.remove(url)
    }

    @discardableResult
    func begin() -> UInt64 {
        task?.cancel()
        return gate.begin()
    }

    func supersede() {
        task?.cancel()
        gate.invalidate()
    }

    func canApply(ticket: UInt64, isCancelled: Bool) -> Bool {
        gate.canApply(ticket: ticket, isCancelled: isCancelled)
    }

    func store(_ task: Task<Void, Never>) {
        self.task = task
    }
}

private func supportedContentTypes() -> [UTType] {
    var types: [UTType] = []
    func append(_ type: UTType?) {
        guard let type, !types.contains(type) else { return }
        types.append(type)
    }
    append(UTType(filenameExtension: "geojson") ?? .json)
    append(.json)
    append(UTType("com.google.earth.kml") ?? UTType(filenameExtension: "kml"))
    append(UTType("com.google.earth.kmz") ?? UTType(filenameExtension: "kmz"))
    append(UTType("com.topografix.gpx") ?? UTType(filenameExtension: "gpx"))
    return types
}

@MainActor
private func showPasteError(_ message: String) {
    let alert = NSAlert()
    alert.messageText = "Paste Failed"
    alert.informativeText = message
    alert.alertStyle = .warning
    alert.addButton(withTitle: "OK")
    alert.runModal()
}

// MARK: - Welcome / drop zone

@MainActor
struct WelcomeView: View {
    @Binding var isDragOver: Bool
    let onOpen: () -> Void
    let onPaste: () -> Void
    @Environment(\.openWindow) private var openWindow

    private var recentItems: [URL] { Array(RecentFiles.shared.urls.prefix(8)) }

    var body: some View {
        HStack(spacing: 0) {
            if !recentItems.isEmpty {
                recentColumn
                Divider()
            }
            welcomeColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // Fill the window. The stack's ideal height is taller than the old
        // minimum, and AppKit clips that overflow at the top and bottom.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            RecentFiles.shared.refresh()
            DefaultApplication.shared.refresh()
        }
    }

    private var welcomeColumn: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 80, height: 80)

                Text("GeoPeek")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.primary)

                Text("Geospatial Quick Look & Viewer")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer().frame(height: 32)

            dropZone

            Spacer().frame(height: 20)

            Button(action: onOpen) {
                Label("Open File…", systemImage: "doc.badge.plus")
                    .frame(minWidth: 180)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .tint(Color(red: 0.976, green: 0.451, blue: 0.086))

            Spacer().frame(height: 8)

            Button(action: onPaste) {
                Label("Paste from Clipboard", systemImage: "doc.on.clipboard")
                    .frame(minWidth: 180)
            }
            .controlSize(.large)
            .buttonStyle(.bordered)

            Spacer().frame(height: 16)

            WelcomeFooter()

            Spacer()
        }
        .padding(.horizontal, 40)
        // The column has to fit the 500pt minimum height with the title bar.
        .padding(.vertical, 12)
    }

    private var recentColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Recent")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.top, 16)
                .padding(.bottom, 6)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(recentItems, id: \.absoluteString) { url in
                        RecentRow(url: url) {
                            openRecent(url, openWindow: openWindow)
                        }
                    }
                }
                .padding(.horizontal, 6)
            }
            .frame(maxHeight: .infinity)
            Divider()
            Button {
                RecentFiles.shared.clear()
            } label: {
                Text("Clear Recents")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.top, 8)
        }
        .frame(width: 280, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        // Outside the max-height frame, so the scroll view shrinks and this
        // inset stays on screen, above the window corner.
        .padding(.bottom, 18)
    }

    private var dropZone: some View {
        let accent = Color(red: 0.976, green: 0.451, blue: 0.086)
        return RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(
                isDragOver ? accent : Color.secondary.opacity(0.30),
                style: StrokeStyle(lineWidth: isDragOver ? 2 : 1.5, dash: [6, 4])
            )
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isDragOver ? accent.opacity(0.07) : Color.clear)
            )
            .frame(width: 260, height: 100)
            .overlay {
                VStack(spacing: 6) {
                    Image(systemName: "arrow.down.doc")
                        .font(.system(size: 22, weight: .light))
                        .foregroundStyle(isDragOver ? accent : .secondary)
                    Text("Drop a file here")
                        .font(.callout)
                        .foregroundStyle(isDragOver ? Color.primary : Color.secondary)
                }
            }
            .animation(.easeInOut(duration: 0.15), value: isDragOver)
    }
}

/// Hint, then the Set as Default… link on the next line.
///
/// The hint keeps the 340pt wrap. The link stays in this column, under the
/// hint, so it does not sit in the Recents sidebar or beside Clear Recents.
/// It is hidden once this app is already the default for every declared type.
private struct WelcomeFooter: View {
    private static let hintWidth: CGFloat = 340

    var body: some View {
        VStack(alignment: .center, spacing: 6) {
            welcomeHint
            if !DefaultApplication.shared.isDefaultForAll {
                setDefaultButton
            }
        }
        .frame(maxWidth: Self.hintWidth)
    }

    private var welcomeHint: some View {
        Text("You can also press **Space** on a GeoJSON, KML, KMZ, or GPX file in Finder to preview it.")
            .font(.caption)
            .foregroundStyle(.tertiary)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .frame(maxWidth: Self.hintWidth)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var setDefaultButton: some View {
        Button("Set as Default…") {
            Task { await DefaultApplication.shared.setAsDefault() }
        }
        .buttonStyle(.link)
        .font(.caption)
        .controlSize(.small)
        .fixedSize()
        .disabled(DefaultApplication.shared.isSetting)
    }
}

@MainActor
private struct RecentRow: View {
    let url: URL
    let onOpen: () -> Void

    @State private var hovering = false
    @State private var hoveredAction: Action?

    private enum Action { case remove, reveal }

    private static let relativeDate: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.dateTimeStyle = .named
        formatter.unitsStyle = .full
        return formatter
    }()

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onOpen) {
                HStack(spacing: 8) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                        .resizable()
                        .frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(url.lastPathComponent)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        subtitle
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if let opened = RecentFiles.shared.openedAt(for: url) {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                Text(Self.relativeDate.localizedString(for: opened, relativeTo: context.date))
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            if hovering {
                HStack(spacing: 2) {
                    actionButton("xmark.circle.fill", action: .remove, help: "Remove from Recents") {
                        RecentFiles.shared.remove(url)
                    }
                    actionButton("magnifyingglass.circle.fill", action: .reveal, help: "Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                }
                .fixedSize()
                .layoutPriority(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(hovering ? Color.primary.opacity(0.06) : Color.clear)
        )
        .onHover { inside in
            hovering = inside
            if !inside { hoveredAction = nil }
        }
    }

    @ViewBuilder
    private var subtitle: some View {
        switch hoveredAction {
        case .remove:
            Text("Remove from Recents")
        case .reveal:
            Text("Show in Finder")
        case nil:
            Text(RecentFiles.shared.abbreviatedParentPath(for: url))
        }
    }

    private func actionButton(
        _ systemName: String,
        action: Action,
        help: LocalizedStringKey,
        perform: @escaping () -> Void
    ) -> some View {
        Button(action: perform) {
            Image(systemName: systemName)
                .font(.system(size: 16))
                .frame(width: 20, height: 20)
        }
        .buttonStyle(.plain)
        .foregroundStyle(hoveredAction == action ? .primary : .secondary)
        .help(Text(help))
        .accessibilityLabel(Text(help))
        .onHover { inside in
            if inside {
                hoveredAction = action
            } else if hoveredAction == action {
                hoveredAction = nil
            }
        }
    }
}

// MARK: - WKURLSchemeHandler for maplibre assets

/// Serves `maplibre-gl.js` and `maplibre-gl.css` from the app bundle via the
/// custom `geopeek://` scheme, letting `loadHTMLString(_:baseURL:)` resolve
/// relative resource URLs without hitting WKWebView's file:// sandbox limits.
@MainActor
private final class MapLibreSchemeHandler: NSObject, WKURLSchemeHandler {

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let requestURL = task.request.url else {
            task.didFailWithError(URLError(.badURL)); return
        }
        let fileName  = requestURL.lastPathComponent          // e.g. "maplibre-gl.js"
        let ext       = (fileName as NSString).pathExtension  // "js" or "css"
        let baseName  = (fileName as NSString).deletingPathExtension  // "maplibre-gl"

        guard !baseName.isEmpty,
              let resourceURL = Bundle.main.url(forResource: baseName,
                                                withExtension: ext),
              let data = try? Data(contentsOf: resourceURL) else {
            task.didFailWithError(URLError(.fileDoesNotExist)); return
        }

        let mime = ext == "js" ? "application/javascript" : "text/css"
        let response = URLResponse(url: requestURL,
                                   mimeType: mime,
                                   expectedContentLength: data.count,
                                   textEncodingName: "utf-8")
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

// MARK: - Map NSViewRepresentable

@MainActor
struct MapView: NSViewRepresentable {
    let fileURL: URL
    var onInaccessible: () -> Void

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        // Serve maplibre-gl.js/.css from the app bundle via a custom scheme so
        // the WKWebView sandbox can load them (file:// doesn't work with
        // loadHTMLString on macOS without loadFileURL, but a scheme handler does).
        config.setURLSchemeHandler(MapLibreSchemeHandler(), forURLScheme: "geopeek")
        config.userContentController.add(context.coordinator, name: "mapReady")
        config.userContentController.add(context.coordinator, name: "basemap")

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = context.coordinator
        wv.uiDelegate = context.coordinator
        // Explicit background prevents white flash before the map renders.
        wv.wantsLayer = true
        let isDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        wv.layer?.backgroundColor = CGColor(
            red: isDark ? 0.11 : 0.95,
            green: isDark ? 0.11 : 0.95,
            blue: isDark ? 0.12 : 0.97,
            alpha: 1.0
        )
        return wv
    }

    func updateNSView(_ wv: WKWebView, context: Context) {
        guard context.coordinator.currentURL != fileURL else { return }
        context.coordinator.currentURL = fileURL
        context.coordinator.load(into: wv, url: fileURL, onInaccessible: onInaccessible)
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        coordinator.cancelLoad()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    // MARK: - Coordinator

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
        var currentURL: URL?
        var onInaccessible: () -> Void = {}
        private var loadGate = FileLoadGate()
        private var loadTask: Task<Void, Never>?
        /// Base URL of the document most recently passed to `loadHTMLString`.
        /// `nil` allows only `about:blank` (the web view's initial empty page).
        private var documentBaseURL: URL?

        // Base URL for the HTML: relative paths ("maplibre-gl.js") resolve to
        // "geopeek://r/maplibre-gl.js", which our scheme handler intercepts.
        private static let baseURL = URL(string: "geopeek://r/")!

        /// Back, or any other removal of this map, must not let the read finish
        /// into Recents or clear a file opened afterwards.
        func cancelLoad() {
            loadTask?.cancel()
            loadGate.invalidate()
        }

        func load(into wv: WKWebView, url: URL, onInaccessible: @escaping () -> Void) {
            self.onInaccessible = onInaccessible
            loadTask?.cancel()
            let ticket = loadGate.begin()
            let name = url.lastPathComponent
            let candidates = RecentFiles.shared.accessCandidates(for: url)
            loadTask = Task(priority: .userInitiated) {
                let preview = await Self.readAndRender(candidates: candidates, fileName: name)
                // A newer file, or a cancel, owns the window. Do not apply
                // this result and do not record a Recent.
                guard self.loadGate.canApply(ticket: ticket, isCancelled: Task.isCancelled),
                      self.currentURL == url else { return }
                self.applyLoadedPreview(preview, url: url, webView: wv)
            }
        }

        private func applyLoadedPreview(_ preview: RenderedPreview?, url: URL, webView wv: WKWebView) {
            guard let preview else {
                onInaccessible()
                return
            }
            documentBaseURL = Coordinator.baseURL
            let ucc = wv.configuration.userContentController
            ucc.removeAllUserScripts()
            // Finder, Open, drop, and Open Recent all arrive here.
            // The Not Valid page is not an open, so it is left out of Recents.
            // Nothing to Preview is a real file, so it is noted.
            switch preview {
            case .map, .fallback, .nothingToPreview:
                RecentFiles.shared.note(url)
            case .invalid:
                break
            }
            switch preview {
            case .map(let html, let userScript):
                ucc.addUserScript(WKUserScript(
                    source: userScript,
                    injectionTime: .atDocumentStart,
                    forMainFrameOnly: true
                ))
                wv.loadHTMLString(html, baseURL: Coordinator.baseURL)
            case .fallback(let html), .invalid(let html), .nothingToPreview(let html):
                wv.loadHTMLString(html, baseURL: Coordinator.baseURL)
            }
        }

        /// Read and render away from the main actor. Cancellation belongs to
        /// the load task that awaits this. The app target does not isolate
        /// the module to the main actor, so `renderFilePreview` stays here.
        @concurrent
        private static func readAndRender(candidates: [URL], fileName: String) async -> RenderedPreview? {
            for candidate in candidates {
                if Task.isCancelled { return nil }
                if let data = contents(of: candidate) {
                    if Task.isCancelled { return nil }
                    let preview = renderFilePreview(data: data, fileName: fileName)
                    // The parse itself does not stop. Drop the page if this
                    // load was cancelled while it ran.
                    if Task.isCancelled { return nil }
                    return preview
                }
            }
            return nil
        }

        private nonisolated static func contents(of url: URL) -> Data? {
            let started = url.startAccessingSecurityScopedResource()
            defer { if started { url.stopAccessingSecurityScopedResource() } }
            return try? Data(contentsOf: url)
        }

        func userContentController(_ ucc: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            if message.name == "basemap" {
                logBasemapStatus(message.body)
                return
            }
            // mapReady — no spinner in the standalone app, nothing to do.
        }

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let decision = decideMapNavigation(
                kind: mapNavigationKind(navigationAction.navigationType),
                url: navigationAction.request.url,
                isMainFrame: navigationAction.targetFrame?.isMainFrame ?? true,
                documentBaseURL: documentBaseURL
            )
            switch decision {
            case .allow:
                decisionHandler(.allow)
            case .openExternally(let url):
                decisionHandler(.cancel)
                openMapLinkInBrowser(url)
            case .cancel:
                decisionHandler(.cancel)
            }
        }

        func webView(_ webView: WKWebView,
                     createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            // MapLibre's logo link uses target="_blank", which asks for a new
            // web view instead of navigating this one. Open it outside.
            if let url = navigationAction.request.url,
               case .openExternally(let external) = decideMapNavigation(
                    kind: .linkActivated,
                    url: url,
                    isMainFrame: false,
                    documentBaseURL: documentBaseURL
               ) {
                openMapLinkInBrowser(external)
            }
            return nil
        }
    }
}

// MARK: - Preview

#Preview {
    ContentView(fileURL: .constant(nil))
}
