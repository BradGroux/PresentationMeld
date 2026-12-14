import AppKit
import UniformTypeIdentifiers
import WebKit

final class Presenter: NSObject, NSApplicationDelegate, NSMenuItemValidation, WKNavigationDelegate, NSWindowDelegate {
    private let defaults = UserDefaults.standard
    private lazy var windowSession = WindowSession(defaults: defaults)
    private var isQuitting = false
    private lazy var preferences = Preferences.load(from: defaults)
    private lazy var about = AboutController()
    private lazy var presenter = PresenterWindow(onHide: { [weak self] in self?.hidePresenter() }) { [weak self] key in
        self?.browser.callAsyncJavaScript("""
            document.body.dispatchEvent(new KeyboardEvent('keydown', {key, bubbles: true}));
            """, arguments: ["key": key], in: nil, in: .page, completionHandler: nil)
    }
    private let notesBridge = SlideNotesBridge()
    private lazy var annotationPalette = verifying ? AnnotationPalette() : windowSession.annotationPalette
    private var editingAnnotationSwatch: Int?
    private lazy var annotationToolbar = AnnotationToolbar(onCommand: { [weak self] command in
        self?.applyAnnotation(command)
    }, onHide: { [weak self] in self?.hideAnnotationToolbar() })
    private lazy var playlist = PlaylistController(defaults: defaults, preview: documentationPlaylist, current: { [weak self] in
        self?.currentEntry
    }, open: { [weak self] entry in
        guard let self else { return }
        if entry.file.standardizedFileURL != self.currentFile {
            self.load(entry.file, root: entry.assetRoot ?? self.assetRoot)
        }
        if !self.window.isVisible && !self.window.isMiniaturized {
            self.window.orderBack(nil)
        }
    })
    private lazy var settings = SettingsController { [weak self] in self?.apply($0) }
    private var window: PresentationWindow!
    private var surface: PresentationSurface!
    private var browser: WKWebView { surface.browser }
    private var annotations: SlideAnnotationCanvas { surface.annotations }
    private var currentFile: URL?
    private var assetRoot: URL?
    private var pendingFile: URL?
    private lazy var deckLocations = verifying ? [:] :
        defaults.dictionary(forKey: "session.deckLocations") as? [String: String] ?? [:]
    private var currentEntry: PlaylistEntry? {
        currentFile.map { PlaylistEntry(file: $0, assetRoot: assetRoot) }
    }

    private let arguments = ProcessInfo.processInfo.arguments
    private var documentationFolder: URL? { argumentURL("--capture-docs") }
    private var verifying: Bool { arguments.contains("--verify-deck") || documentationFolder != nil }
    private var documentationPlaylist: [PlaylistEntry]? {
        guard documentationFolder != nil, let gettingStarted else { return nil }
        return [PlaylistEntry(file: gettingStarted)]
    }
    private var gettingStarted: URL? { Bundle.main.url(forResource: "Getting Started", withExtension: "html") }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if verifying {
            preferences = Preferences(resolution: .standard, borderless: true, hideSlideControls: true, reopenFile: true)
        }
        if documentationFolder != nil { NSApp.appearance = NSAppearance(named: .darkAqua) }
        let configuration = WKWebViewConfiguration()
        configuration.preferences.isElementFullscreenEnabled = false
        configuration.userContentController.add(notesBridge, name: SlideNotesBridge.channel)
        configureSlideControls(in: configuration.userContentController)
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        notesBridge.readsNotes = preferences.presenterNotes
        notesBridge.onSlide = { [weak self] in self?.annotations.setSlide($0) }
        notesBridge.onUpdate = { [weak self] in self?.presenter.update($0) }
        notesBridge.onOpen = { [weak self] in self?.showPresenter(expanded: true) }
        surface = PresentationSurface(browser: webView, resolution: preferences.resolution)
        window = PresentationWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 540),
                                    styleMask: preferences.borderless ? PresentationWindow.borderless : PresentationWindow.framed,
                                    backing: .buffered, defer: false)
        window.delegate = self
        window.collectionBehavior = [.fullScreenNone]
        window.title = "PresentationMeld"
        window.backgroundColor = .black
        window.hasShadow = !preferences.borderless
        window.isReleasedWhenClosed = false
        window.contentView = surface
        annotations.setPaint(annotationPalette.selectedColor)
        annotations.onChange = { [weak self] in
            guard let self else { return }
            self.annotationToolbar.update(self.annotations, palette: self.annotationPalette)
        }
        let handleAnnotationKey: (UInt16) -> Bool = { [weak self] in self?.handleAnnotationKey($0) ?? false }
        presenter.handleAnnotationKey = handleAnnotationKey
        window.handleAnnotationKey = handleAnnotationKey
        setupMenu()
        NotificationCenter.default.addObserver(self, selector: #selector(presenterDisplaysChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
        setWindowConstraints()
        connectZoomButton()
        if verifying || !windowSession.restoreFrame(of: window, kind: .slides) {
            window.place(on: NSScreen.presentationDisplay(for: preferences.slideDisplay))
            window.sizeToPixels(preferences.resolution)
        }
        if documentationFolder == nil { showPresentation() }
        else { window.orderFront(nil) }

        let reopen = !verifying && preferences.reopenFile ? defaults.url(forKey: "lastFile") : nil
        if let file = argumentURL("--file") ?? pendingFile ?? reopen,
           FileManager.default.isReadableFile(atPath: file.path) {
            let savedRoot = file == reopen ? defaults.url(forKey: "assetRoot") : nil
            load(file, root: argumentURL("--asset-root") ?? savedRoot)
        } else if let gettingStarted {
            load(gettingStarted, root: nil, rememberFile: false)
        }
        if !verifying { restoreWindowSession() }
    }

    private func restoreWindowSession() {
        if let presenterWindow = presenter.window {
            let expanded = windowSession.presenterWasExpanded
            presenter.restoreMode(expanded: expanded, height: windowSession.presenterExpandedHeight)
            presenter.hasPlacedWindow = windowSession.restorePresenterFrame(of: presenterWindow)
        }
        if let playlistWindow = playlist.window {
            playlist.hasPlacedWindow = windowSession.restoreFrame(of: playlistWindow, kind: .playlist)
            observeAuxiliaryClose(playlistWindow)
        }
        if let toolbarWindow = annotationToolbar.window {
            annotationToolbar.restore(windowSession.annotationLayout)
            annotationToolbar.hasPlacedWindow = windowSession.restoreFrame(of: toolbarWindow, kind: .annotations, restoresSize: false)
            annotationToolbar.onLayoutChange = { [weak self] in self?.windowSession.rememberAnnotationLayout($0) }
        }
        for sessionWindow in [window, presenter.window, playlist.window, annotationToolbar.window].compactMap({ $0 }) {
            for notification in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(windowFrameChanged),
                    name: notification, object: sessionWindow)
            }
        }
        restoreAuxiliaryWindows()
        window.makeKey()
        window.makeFirstResponder(browser)
    }

    private func observeAuxiliaryClose(_ window: NSWindow) {
        NotificationCenter.default.addObserver(self, selector: #selector(auxiliaryWindowClosed),
            name: NSWindow.willCloseNotification, object: window)
    }

    private func restoreAuxiliaryWindows() {
        if preferences.playlist && windowSession.wasShown(.playlist) { showPlaylist() }
        if preferences.presenterNotes && windowSession.presenterWasShown { showPresenter(expanded: presenter.isExpanded) }
        if windowSession.wasShown(.annotations) { showAnnotationToolbar() }
    }

    private func rememberFrame(_ window: NSWindow) {
        guard !verifying, window.isVisible, !window.isMiniaturized else { return }
        if window === self.window {
            windowSession.rememberFrame(of: window, kind: .slides)
        } else if window === presenter.window {
            windowSession.rememberFrame(of: window, kind: .presenter)
            windowSession.rememberPresenterMode(expanded: presenter.isExpanded,
                expandedHeight: presenter.isExpanded ? window.frame.height : presenter.expandedHeight)
        } else if window === playlist.window {
            windowSession.rememberFrame(of: window, kind: .playlist)
        } else if window === annotationToolbar.window {
            windowSession.rememberFrame(of: window, kind: .annotations)
        }
    }

    @objc private func windowFrameChanged(_ notification: Notification) {
        if let window = notification.object as? NSWindow { rememberFrame(window) }
    }

    @objc private func auxiliaryWindowClosed(_ notification: Notification) {
        guard !isQuitting, let window = notification.object as? NSWindow else { return }
        if window === playlist.window {
            setWindowShown(false, kind: .playlist)
        }
    }

    private func setWindowShown(_ shown: Bool, kind: WindowSession.Kind) {
        if !verifying { windowSession.setShown(shown, kind: kind) }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        isQuitting = true
        rememberDeckLocation()
        if !verifying {
            for sessionWindow in [window, presenter.window, playlist.window, annotationToolbar.window].compactMap({ $0 }) {
                rememberFrame(sessionWindow)
            }
        }
        return .terminateNow
    }

    private func argumentURL(_ option: String) -> URL? {
        guard let index = arguments.firstIndex(of: option), arguments.indices.contains(index + 1) else { return nil }
        return URL(fileURLWithPath: arguments[index + 1])
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let file = urls.first(where: { $0.isFileURL && ["htm", "html"].contains($0.pathExtension.lowercased()) }) else { return }
        if window == nil {
            pendingFile = file
        } else {
            load(file, root: assetRoot)
            showPresentation()
        }
    }

    private func load(_ file: URL, root: URL?, location: URL? = nil, rememberFile: Bool = true) {
        let file = file.standardizedFileURL
        let folder = root?.standardizedFileURL
        let containsFile = folder.map {
            let prefix = $0.path.hasSuffix("/") ? $0.path : $0.path + "/"
            return file.path.hasPrefix(prefix)
        } ?? false
        rememberDeckLocation()
        annotations.resetDocument()
        currentFile = file
        notesBridge.document = file
        if preferences.presenterNotes { presenter.update(nil) }
        assetRoot = containsFile ? folder : file.deletingLastPathComponent()
        if !verifying && rememberFile {
            defaults.set(file, forKey: "lastFile")
            defaults.set(assetRoot, forKey: "assetRoot")
        }
        if !verifying, let currentEntry { playlist.updateAssetRoot(currentEntry) }
        let savedLocation = deckLocations[file.path].flatMap(URL.init(string:))
        let destination = location ?? savedLocation ?? file
        let localURL = destination.isFileURL && destination.standardizedFileURL.path == file.path ? destination : file
        browser.loadFileURL(localURL, allowingReadAccessTo: assetRoot ?? file.deletingLastPathComponent())
    }

    private func rememberDeckLocation() {
        guard let file = currentFile, let location = browser.url, location.isFileURL,
              location.standardizedFileURL.path == file.path else { return }
        deckLocations[file.path] = location.absoluteString
        if !verifying { defaults.set(deckLocations, forKey: "session.deckLocations") }
    }

    @objc private func openGettingStarted() {
        guard let gettingStarted else { return }
        load(gettingStarted, root: nil, location: gettingStarted, rememberFile: false)
        showPresentation()
    }

    @objc private func openFile() {
        let picker = NSOpenPanel()
        picker.title = "Open HTML Presentation"
        picker.directoryURL = currentFile?.deletingLastPathComponent()
        picker.allowedContentTypes = [.html]
        if picker.runModal() == .OK, let file = picker.url {
            load(file, root: assetRoot)
            showPresentation()
        }
    }

    @objc private func chooseAssetFolder() {
        guard let currentFile else { return }
        let picker = NSOpenPanel()
        picker.title = "Choose Asset Folder"
        picker.message = "Choose a folder that contains both the HTML file and its shared assets."
        picker.directoryURL = assetRoot
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        guard picker.runModal() == .OK, let folder = picker.url else { return }
        let prefix = folder.path == "/" ? "/" : folder.path + "/"
        guard currentFile.path.hasPrefix(prefix) else {
            let alert = NSAlert()
            alert.messageText = "Choose a folder containing the HTML file."
            alert.runModal()
            return
        }
        let location = browser.url?.path == currentFile.path ? browser.url : nil
        load(currentFile, root: folder, location: location)
    }

    @objc private func showPresentation() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeFirstResponder(browser)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag || !window.isVisible {
            showPresentation()
            if !verifying { restoreAuxiliaryWindows() }
        }
        return true
    }

    @objc private func showSettings() { settings.show(preferences) }

    @objc private func showAbout() { about.showWindow(nil) }

    private func showPlaylist() {
        playlist.show(on: NSScreen.presentationDisplay(for: preferences.playlistDisplay))
        setWindowShown(true, kind: .playlist)
        if let playlistWindow = playlist.window { rememberFrame(playlistWindow) }
    }

    private func showPresenter(expanded: Bool) {
        guard preferences.presenterNotes, currentFile != nil else { return }
        presenter.setExpanded(expanded)
        presenter.show(beside: window, displayID: preferences.notesDisplay, useOtherDisplay: preferences.notesOnOtherDisplay)
        setWindowShown(true, kind: .presenter)
        if let panel = presenter.window { rememberFrame(panel) }
    }

    private func hidePresenter() {
        if let panel = presenter.window { rememberFrame(panel) }
        presenter.hide()
        setWindowShown(false, kind: .presenter)
    }

    private func togglePresenter(expanded: Bool) {
        if isShown(presenter.window), presenter.isExpanded == expanded { hidePresenter() }
        else { showPresenter(expanded: expanded) }
    }

    @objc private func toggleCompactCue() { togglePresenter(expanded: false) }

    @objc private func toggleTranscript() { togglePresenter(expanded: true) }

    @objc private func togglePresenterMode() { presenter.toggleExpanded() }

    @objc private func togglePresenterTimer() { presenter.toggleTimer() }

    private func showAnnotationToolbar() {
        let screen = isShown(presenter.window) ? (presenter.window?.screen ?? window.screen) : window.screen
        annotationToolbar.update(annotations, palette: annotationPalette)
        annotationToolbar.show(on: screen)
        setWindowShown(true, kind: .annotations)
        if let panel = annotationToolbar.window { rememberFrame(panel) }
    }

    private func hideAnnotationToolbar() {
        if let panel = annotationToolbar.window { rememberFrame(panel) }
        annotations.setDrawing(false)
        annotationToolbar.hide()
        setWindowShown(false, kind: .annotations)
    }

    @objc private func toggleAnnotationToolbar() {
        if isShown(annotationToolbar.window) { hideAnnotationToolbar() }
        else { showAnnotationToolbar() }
    }

    @objc private func findAnnotationToolbar() { showAnnotationToolbar() }

    @objc private func chooseAnnotationLayout(_ item: NSMenuItem) {
        guard let orientation = AnnotationToolbarLayout.Orientation(rawValue: item.tag) else { return }
        annotationToolbar.setLayout(orientation: orientation)
        showAnnotationToolbar()
    }

    @objc private func chooseAnnotationToolbarSize(_ item: NSMenuItem) {
        annotationToolbar.setSize(CGFloat(item.tag) / 100)
        showAnnotationToolbar()
    }

    private func applyAnnotation(_ command: AnnotationCommand) {
        guard annotations.isReady else { return }
        switch command {
        case .toggle:
            setAnnotationDrawing(!annotations.isDrawing)
        case .cursor: setAnnotationDrawing(false)
        case .undo: annotations.undo()
        case .redo: annotations.redo()
        case .clear: annotations.clear()
        case .hide: annotations.toggleInkVisibility()
        case .tool(let tool):
            annotations.tool = tool
            if !annotations.isDrawing { setAnnotationDrawing(true) }
        case .swatch(let index):
            if annotationPalette.select(index) { updateAnnotationPalette() }
        case .ink(let ink): replaceAnnotationSwatch(ink.paint, at: annotationPalette.selectedIndex)
        case .width(let width): annotations.setWidth(width)
        case .board(let board): annotations.setBoard(board)
        case .customColor:
            let panel = NSColorPanel.shared
            panel.showsAlpha = false
            panel.isContinuous = false
            panel.setTarget(nil)
            panel.color = annotationPalette.selectedColor.color
            editingAnnotationSwatch = annotationPalette.selectedIndex
            panel.setTarget(self)
            panel.setAction(#selector(changeAnnotationColor(_:)))
            panel.orderFront(nil)
        }
    }

    private func replaceAnnotationSwatch(_ color: AnnotationPaint, at index: Int) {
        annotationPalette.replace(color, at: index)
        if index == annotationPalette.selectedIndex {
            updateAnnotationPalette()
        } else {
            if !verifying { windowSession.rememberAnnotationPalette(annotationPalette) }
            annotationToolbar.update(annotations, palette: annotationPalette)
        }
    }

    private func updateAnnotationPalette() {
        if !verifying { windowSession.rememberAnnotationPalette(annotationPalette) }
        annotations.setPaint(annotationPalette.selectedColor)
    }

    private func setAnnotationDrawing(_ drawing: Bool) {
        annotations.setDrawing(drawing)
        if drawing {
            if documentationFolder == nil { showPresentation() }
            showAnnotationToolbar()
        }
    }

    private func handleAnnotationKey(_ code: UInt16) -> Bool {
        if annotations.isEditingText { return code == 53 && annotations.finishTextEditing(commit: false) }
        guard annotations.isDrawing else { return false }
        switch code {
        case 53:
            annotations.setDrawing(false)
            return true
        case 51, 117:
            return annotations.deleteSelection()
        default:
            return false
        }
    }

    @objc private func toggleAnnotation() { applyAnnotation(.toggle) }
    @objc private func annotationCursor() { applyAnnotation(.cursor) }
    @objc private func undoAnnotation() { applyAnnotation(.undo) }
    @objc private func redoAnnotation() { applyAnnotation(.redo) }
    @objc private func clearAnnotations() { applyAnnotation(.clear) }
    @objc private func toggleAnnotationVisibility() { applyAnnotation(.hide) }
    @objc private func customAnnotationInk() { applyAnnotation(.customColor) }

    @objc private func changeAnnotationColor(_ panel: NSColorPanel) {
        if let index = editingAnnotationSwatch, let paint = AnnotationPaint(panel.color) {
            replaceAnnotationSwatch(paint, at: index)
        }
    }

    @objc private func chooseAnnotationTool(_ item: NSMenuItem) {
        if let tool = AnnotationTool(rawValue: item.tag) { applyAnnotation(.tool(tool)) }
    }

    @objc private func chooseAnnotationInk(_ item: NSMenuItem) {
        if let ink = AnnotationInk(rawValue: item.tag) { applyAnnotation(.ink(ink)) }
    }

    @objc private func chooseAnnotationWidth(_ item: NSMenuItem) { applyAnnotation(.width(item.tag)) }

    @objc private func chooseAnnotationBoard(_ item: NSMenuItem) {
        if let board = AnnotationBoard(rawValue: item.tag) { applyAnnotation(.board(board)) }
    }

    @objc private func openAnnotationSession() {
        let panel = NSOpenPanel()
        panel.title = "Open Annotations"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let session = try SlideAnnotationSession(data: Data(contentsOf: url))
            if !annotations.session.slides.isEmpty {
                let alert = NSAlert()
                alert.messageText = "Replace the annotations in this deck?"
                alert.addButton(withTitle: "Replace")
                alert.addButton(withTitle: "Cancel")
                guard alert.runModal() == .alertFirstButtonReturn else { return }
            }
            annotations.restore(session)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    @objc private func saveAnnotationSession() {
        let panel = NSSavePanel()
        panel.title = "Save Annotations"
        panel.allowedContentTypes = [.json]
        let deck = currentFile?.deletingPathExtension().lastPathComponent ?? "Deck"
        panel.nameFieldStringValue = "\(deck)-annotations.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try annotations.session.encoded().write(to: url, options: .atomic) }
        catch { NSAlert(error: error).runModal() }
    }

    @objc private func exportAnnotatedSlide() { exportAnnotationPNG(inkOnly: false) }
    @objc private func exportAnnotationInk() { exportAnnotationPNG(inkOnly: true) }

    private func exportAnnotationPNG(inkOnly: Bool) {
        let panel = NSSavePanel()
        panel.title = inkOnly ? "Export Annotation Ink" : "Export Annotated Slide"
        panel.allowedContentTypes = [.png]
        let deck = currentFile?.deletingPathExtension().lastPathComponent ?? "Deck"
        panel.nameFieldStringValue = "\(deck)-\(inkOnly ? "ink" : "slide").png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { @MainActor in
            do {
                let data = try await AnnotationExport.png(from: browser, canvas: annotations, size: preferences.resolution.size,
                                                          inkOnly: inkOnly)
                try data.write(to: url, options: .atomic)
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    @objc private func moveCueToCamera() {
        guard preferences.presenterNotes, currentFile != nil else { return }
        presenter.setExpanded(false)
        presenter.place(beside: window, displayID: "", useOtherDisplay: false, nearCamera: true)
        showPresenter(expanded: false)
    }

    @objc private func presenterDisplaysChanged() {
        if let panel = annotationToolbar.window, panel.isVisible,
           !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(panel.frame) }) {
            annotationToolbar.hasPlacedWindow = false
            showAnnotationToolbar()
        }
        guard let panel = presenter.window, panel.isVisible,
              !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(panel.frame) }) else { return }
        presenter.place(beside: window, displayID: preferences.notesDisplay, useOtherDisplay: preferences.notesOnOtherDisplay)
    }

    private func isShown(_ window: NSWindow?) -> Bool {
        window?.isVisible == true && window?.isMiniaturized == false
    }

    @objc private func togglePlaylist() {
        guard preferences.playlist else { return }
        if isShown(playlist.window) {
            playlist.window?.orderOut(nil)
            setWindowShown(false, kind: .playlist)
        } else {
            showPlaylist()
        }
    }

    @objc private func previousDeck() {
        if preferences.playlist { playlist.step(-1) }
    }

    @objc private func nextDeck() {
        if preferences.playlist { playlist.step(1) }
    }

    @objc private func toggleFrame() {
        var next = preferences
        next.borderless.toggle()
        apply(next)
        settings.update(preferences)
    }

    @objc private func toggleMaximize() {
        window.toggleMaximize(preferences.resolution)
        showPresentation()
    }

    @objc private func actualPixels() {
        window.sizeToPixels(preferences.resolution)
        showPresentation()
    }

    @objc private func closeWindow() {
        if NSApp.keyWindow === presenter.window { hidePresenter() }
        else { NSApp.keyWindow?.close() }
    }

    func windowWillClose(_ notification: Notification) {
        if notification.object as? NSWindow === window {
            annotations.setDrawing(false)
            rememberDeckLocation()
            playlist.window?.orderOut(nil)
            presenter.hide()
            annotationToolbar.hide()
        }
    }

    private func apply(_ next: Preferences) {
        let previous = preferences
        let changedResolution = next.resolution != preferences.resolution
        let changedFrame = next.borderless != preferences.borderless
        let wasMaximized = window.isMaximized && (changedResolution || changedFrame)
        if wasMaximized { window.toggleMaximize(preferences.resolution) }
        preferences = next
        if !verifying { next.save(to: defaults) }
        window.setBorderless(next.borderless)
        surface.resolution = next.resolution
        setWindowConstraints()
        connectZoomButton()
        if changedResolution { window.sizeToPixels(next.resolution) }
        if wasMaximized { window.toggleMaximize(next.resolution) }
        if next.slideDisplay != previous.slideDisplay, let display = NSScreen.presentationDisplay(for: next.slideDisplay) {
            window.place(on: display)
            window.sizeToPixels(next.resolution)
        }
        if next.presenterNotes != previous.presenterNotes {
            if !next.presenterNotes {
                if presenter.timerIsRunning { presenter.toggleTimer() }
                hidePresenter()
            }
            notesBridge.readsNotes = next.presenterNotes
            notesBridge.install(in: browser)
        }
        if next.notesDisplay != previous.notesDisplay ||
            (presenter.isExpanded && next.notesDisplay.isEmpty && next.notesOnOtherDisplay != previous.notesOnOtherDisplay) {
            presenter.hasPlacedWindow = false
            if isShown(presenter.window) {
                presenter.place(beside: window, displayID: next.notesDisplay, useOtherDisplay: next.notesOnOtherDisplay)
            } else if !verifying {
                windowSession.clearPresenterFrame()
            }
        }
        if !next.playlist && previous.playlist { playlist.close() }
        if next.playlistDisplay != previous.playlistDisplay {
            playlist.window?.place(on: NSScreen.presentationDisplay(for: next.playlistDisplay))
        }
        if next.hideSlideControls != previous.hideSlideControls {
            configureSlideControls(in: browser.configuration.userContentController)
            browser.evaluateJavaScript(slideControlsScript, completionHandler: nil)
        }
        if window.isKeyWindow { window.makeFirstResponder(browser) }
    }

    private func setWindowConstraints() {
        let resolution = preferences.resolution
        window.contentAspectRatio = resolution.size
        var minimumScale = max(240 / resolution.size.width, 135 / resolution.size.height)
        if let display = window.display {
            minimumScale = min(minimumScale, resolution.scale(toFit: window.contentRect(forFrameRect: display.visibleFrame).size))
        }
        window.contentMinSize = resolution.scaled(by: minimumScale)
    }

    private func connectZoomButton() {
        let zoom = window.standardWindowButton(.zoomButton)
        zoom?.target = self
        zoom?.action = #selector(toggleMaximize)
        surface.needsLayout = true
    }

    private func setupMenu() {
        let bar = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let entry = NSMenuItem()
            let submenu = NSMenu(title: title)
            entry.submenu = submenu
            bar.addItem(entry)
            return submenu
        }
        func add(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String = "",
                 modifiers: NSEvent.ModifierFlags = [.command]) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.target = self
            item.keyEquivalentModifierMask = modifiers
        }

        let application = menu("PresentationMeld")
        add(application, "About PresentationMeld", #selector(showAbout))
        application.addItem(.separator())
        add(application, "Settings…", #selector(showSettings), ",")
        application.addItem(.separator())
        application.addItem(withTitle: "Hide PresentationMeld", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        application.addItem(withTitle: "Quit PresentationMeld", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = menu("File")
        add(file, "Open HTML File…", #selector(openFile), "o")
        add(file, "Choose Asset Folder…", #selector(chooseAssetFolder))
        file.addItem(.separator())
        add(file, "Close Window", #selector(closeWindow), "w")
        let edit = menu("Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Select All", action: #selector(NSResponder.selectAll(_:)), keyEquivalent: "a")
        let view = menu("View")
        add(view, "Show Full Transcript", #selector(toggleTranscript), "n", modifiers: [.command, .shift])
        add(view, "Show Compact Cue", #selector(toggleCompactCue), "c", modifiers: [.command, .shift])
        add(view, "Expand Presenter", #selector(togglePresenterMode), "c", modifiers: [.command, .option])
        add(view, "Move Cue to Camera", #selector(moveCueToCamera))
        add(view, "Start Presenter Timer", #selector(togglePresenterTimer))
        view.addItem(.separator())
        add(view, "Show Playlist", #selector(togglePlaylist), "l", modifiers: [.command, .shift])
        add(view, "Annotate Slides", #selector(toggleAnnotation), "a", modifiers: [.command, .shift])
        add(view, "Show Annotation Toolbar", #selector(toggleAnnotationToolbar))

        let annotate = menu("Annotate")
        add(annotate, "Annotate Slides", #selector(toggleAnnotation))
        add(annotate, "Show Annotation Toolbar", #selector(toggleAnnotationToolbar))
        add(annotate, "Hide Annotations", #selector(toggleAnnotationVisibility))
        func choices(_ title: String, _ action: Selector, _ options: [(String, Int, NSImage?)]) -> NSMenu {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: title)
            for (label, tag, image) in options {
                let choice = submenu.addItem(withTitle: label, action: action, keyEquivalent: "")
                choice.target = self
                choice.tag = tag
                choice.image = image
            }
            item.submenu = submenu
            annotate.addItem(item)
            return submenu
        }
        let toolChoices = choices("Tool", #selector(chooseAnnotationTool(_:)), AnnotationTool.allCases.map { ($0.title, $0.rawValue, nil) })
        let cursor = NSMenuItem(title: "Cursor", action: #selector(annotationCursor), keyEquivalent: "")
        cursor.target = self
        toolChoices.insertItem(cursor, at: 0)
        let ink = choices("Replace Selected Swatch", #selector(chooseAnnotationInk(_:)), AnnotationInk.allCases.map { ($0.title, $0.rawValue, $0.swatch) })
        add(ink, "Custom Color…", #selector(customAnnotationInk))
        _ = choices("Stroke Width", #selector(chooseAnnotationWidth(_:)), SlideAnnotationCanvas.widths.map { ("\($0) px", $0, nil) })
        _ = choices("Background", #selector(chooseAnnotationBoard(_:)), AnnotationBoard.allCases.map { ($0.title, $0.rawValue, nil) })
        let layouts = choices("Toolbar Layout", #selector(chooseAnnotationLayout(_:)), [
            ("Horizontal", 0, nil), ("Vertical", 1, nil)
        ])
        layouts.addItem(.separator())
        add(layouts, "Find Toolbar", #selector(findAnnotationToolbar))
        _ = choices("Toolbar Size", #selector(chooseAnnotationToolbarSize(_:)), [
            ("Small", 80, nil), ("Standard", 100, nil), ("Large", 140, nil)
        ])
        annotate.addItem(.separator())
        add(annotate, "Undo Annotation", #selector(undoAnnotation), "z", modifiers: [.command, .option])
        add(annotate, "Redo Annotation", #selector(redoAnnotation), "z", modifiers: [.command, .option, .shift])
        add(annotate, "Clear Slide Annotations", #selector(clearAnnotations))
        annotate.addItem(.separator())
        add(annotate, "Open Annotations…", #selector(openAnnotationSession))
        add(annotate, "Save Annotations…", #selector(saveAnnotationSession))
        add(annotate, "Export Annotated Slide…", #selector(exportAnnotatedSlide))
        add(annotate, "Export Annotation Ink…", #selector(exportAnnotationInk))

        let window = menu("Window")
        add(window, "Show Presentation", #selector(showPresentation), "p", modifiers: [.command, .shift])
        add(window, "Maximize Window", #selector(toggleMaximize), "m", modifiers: [.command, .shift])
        add(window, "Actual Pixels", #selector(actualPixels), "0")
        add(window, "Borderless Window", #selector(toggleFrame), "k", modifiers: [.command, .shift])
        window.addItem(.separator())
        add(window, "Previous Playlist Deck", #selector(previousDeck), "p", modifiers: [.command, .option])
        add(window, "Next Playlist Deck", #selector(nextDeck), "n", modifiers: [.command, .option])
        let help = menu("Help")
        add(help, "Getting Started", #selector(openGettingStarted))
        NSApp.windowsMenu = window
        NSApp.helpMenu = help
        NSApp.mainMenu = bar
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(chooseAnnotationLayout(_:)):
            item.state = item.tag == annotationToolbar.layout.orientation.rawValue ? .on : .off
            return currentFile != nil
        case #selector(chooseAnnotationToolbarSize(_:)):
            item.state = abs(annotationToolbar.layout.scale - CGFloat(item.tag) / 100) < 0.005 ? .on : .off
            return currentFile != nil
        case #selector(findAnnotationToolbar):
            return currentFile != nil
        case #selector(toggleAnnotationToolbar):
            item.title = isShown(annotationToolbar.window) ? "Hide Annotation Toolbar" : "Show Annotation Toolbar"
            return currentFile != nil
        case #selector(toggleAnnotation):
            item.title = annotations.isDrawing ? "Stop Drawing" : "Annotate Slides"
            return annotations.isReady
        case #selector(toggleAnnotationVisibility):
            item.title = annotations.inkVisible ? "Hide Annotations" : "Show Annotations"
            return annotations.isReady
        case #selector(chooseAnnotationTool(_:)):
            item.state = annotations.isDrawing && item.tag == annotations.tool.rawValue ? .on : .off
            return annotations.isReady
        case #selector(annotationCursor):
            item.state = annotations.isDrawing ? .off : .on
            return annotations.isReady
        case #selector(chooseAnnotationInk(_:)):
            item.state = AnnotationInk(rawValue: item.tag)?.paint == annotationPalette.selectedColor ? .on : .off
            return annotations.isReady
        case #selector(chooseAnnotationWidth(_:)):
            item.state = item.tag == annotations.width ? .on : .off
            return annotations.isReady
        case #selector(chooseAnnotationBoard(_:)):
            item.state = item.tag == annotations.board.rawValue ? .on : .off
            return annotations.isReady
        case #selector(undoAnnotation): return annotations.canUndo
        case #selector(redoAnnotation): return annotations.canRedo
        case #selector(clearAnnotations): return annotations.hasMarks
        case #selector(saveAnnotationSession): return !annotations.session.slides.isEmpty
        case #selector(exportAnnotationInk): return annotations.hasMarks && annotations.inkVisible
        case #selector(openAnnotationSession), #selector(exportAnnotatedSlide), #selector(customAnnotationInk):
            return annotations.isReady
        case #selector(toggleTranscript):
            item.title = isShown(presenter.window) && presenter.isExpanded ? "Hide Presenter" : "Show Full Transcript"
            return preferences.presenterNotes && currentFile != nil
        case #selector(toggleCompactCue):
            item.title = isShown(presenter.window) && !presenter.isExpanded ? "Hide Presenter" : "Show Compact Cue"
            return preferences.presenterNotes && currentFile != nil
        case #selector(togglePresenterMode):
            item.title = presenter.isExpanded ? "Collapse Presenter" : "Expand Presenter"
            return preferences.presenterNotes && isShown(presenter.window)
        case #selector(moveCueToCamera):
            return preferences.presenterNotes && currentFile != nil
        case #selector(togglePresenterTimer):
            item.title = presenter.timerIsRunning ? "Stop Presenter Timer" : "Start Presenter Timer"
            return preferences.presenterNotes && isShown(presenter.window)
        default:
            break
        }
        if item.action == #selector(togglePlaylist) {
            item.title = isShown(playlist.window) ? "Hide Playlist" : "Show Playlist"
            return preferences.playlist
        }
        if item.action == #selector(previousDeck) { return preferences.playlist && playlist.canStep(-1) }
        if item.action == #selector(nextDeck) { return preferences.playlist && playlist.canStep(1) }
        if item.action == #selector(chooseAssetFolder) { return currentFile != nil }
        if item.action == #selector(toggleFrame) { item.state = window.isBorderless ? .on : .off }
        if item.action == #selector(toggleMaximize) {
            item.title = window.isMaximized ? "Restore Window Size" : "Maximize Window"
        }
        return true
    }

    private func configureSlideControls(in controller: WKUserContentController) {
        controller.removeAllUserScripts()
        if preferences.hideSlideControls {
            controller.addUserScript(WKUserScript(source: slideControlsScript, injectionTime: .atDocumentStart,
                                                  forMainFrameOnly: true))
        }
    }

    private var slideControlsScript: String {
        """
            (() => {
                const id = 'presentationmeld-slide-controls';
                document.getElementById(id)?.remove();
                if (!\(preferences.hideSlideControls)) return;
                const style = document.createElement('style');
                style.id = id;
                style.textContent = [
                    '[data-presentation-control]',
                    '.reveal > :is(.controls, .progress)',
                    '.stage:has(> .slide) > :is(.nav, .progress)',
                    '.stage:has(> .slide) :is(.transcript-excerpt, .practice)',
                    '.stage > .slide[data-script-page]::before'
                ].join(',') + '{display:none!important}';
                if (document.head ?? document.documentElement) {
                    (document.head ?? document.documentElement).append(style);
                } else {
                    document.addEventListener('DOMContentLoaded', () => document.head.append(style), {once: true});
                }
            })()
            """
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        annotations.resetDocument()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        window.title = webView.title.flatMap { $0.isEmpty ? nil : $0 } ?? "PresentationMeld"
        if window.isKeyWindow { window.makeFirstResponder(browser) }
        annotations.setSlide(webView.url?.absoluteString)
        notesBridge.install(in: webView)
        if let folder = documentationFolder {
            Task { await captureDocumentation(in: folder) }
        } else if verifying {
            Task { await verify() }
        }
    }

    @MainActor private func captureDocumentation(in folder: URL) async {
        do {
            try await DocumentationCapture.captureSlide(browser, in: folder)
            let expected = try await browser.evaluateJavaScript("""
                document.body.dispatchEvent(new KeyboardEvent('keydown', {key: 'ArrowRight', bubbles: true}));
                document.querySelector('[data-presentation-slide][aria-current="true"] [data-presentation-notes] p')
                    ?.textContent.trim() ?? '';
                """) as? String ?? ""
            for _ in 0..<20 where !presenter.transcriptText.hasPrefix(expected) {
                try await Task.sleep(for: .milliseconds(50))
            }
            guard !expected.isEmpty, presenter.transcriptText.hasPrefix(expected) else {
                throw DocumentationCapture.CaptureError.missingImage("updated transcript")
            }
            showPresenter(expanded: false)
            guard let cueWindow = presenter.window, cueWindow.isVisible, let screen = cueWindow.screen,
                  cueWindow.frame.maxY <= screen.frame.maxY - screen.safeAreaInsets.top,
                  presenter.progressText == "Slide 2/9", !presenter.timerIsRunning else {
                throw DocumentationCapture.CaptureError.missingImage("compact presenter")
            }
            try DocumentationCapture.captureWindow(cueWindow, named: "camera-cue", in: folder)
            let compactFrame = cueWindow.frame
            presenter.toggleTimer()
            showPresenter(expanded: true)
            guard presenter.window === cueWindow, cueWindow.frame.height > compactFrame.height,
                  cueWindow.frame.maxY == compactFrame.maxY, presenter.timerIsRunning else {
                throw DocumentationCapture.CaptureError.missingImage("expanded presenter")
            }
            presenter.toggleTimer()
            try DocumentationCapture.captureWindow(cueWindow, named: "transcript", in: folder)
            let adjustedFrame = NSRect(x: screen.visibleFrame.minX + 40, y: screen.visibleFrame.midY - 100,
                                       width: 440, height: 224).integral
            cueWindow.setFrame(adjustedFrame, display: true)
            presenter.setExpanded(false)
            presenter.setExpanded(true)
            guard cueWindow.frame == adjustedFrame, !presenter.timerIsRunning else {
                throw DocumentationCapture.CaptureError.missingImage("resized presenter")
            }
            hidePresenter()
            try await DocumentationCapture.captureAnnotations(surface, in: folder)
            showAnnotationToolbar()
            guard let toolWindow = annotationToolbar.window, toolWindow !== window else {
                throw DocumentationCapture.CaptureError.annotationCheck("independent toolbar window")
            }
            try DocumentationCapture.captureToolbar(annotationToolbar, canvas: annotations, in: folder)
            hideAnnotationToolbar()
            try DocumentationCapture.captureWindow(playlist.window, named: "playlist", in: folder)
            settings.update(preferences)
            try DocumentationCapture.captureWindow(settings.window, named: "settings", in: folder)
            let annotationExercise = try await browser.evaluateJavaScript("""
                for (const key of ['End', 'ArrowLeft', 'ArrowLeft']) {
                    document.body.dispatchEvent(new KeyboardEvent('keydown', {key, bubbles: true}));
                }
                document.querySelector('#annotate[aria-current="true"] .tool-strip') !== null;
                """) as? Bool ?? false
            guard annotationExercise else { throw DocumentationCapture.CaptureError.missingImage("annotation exercise") }
            try await DocumentationCapture.captureSlide(browser, named: "getting-started-annotate", width: 960, in: folder)
            try Data().write(to: folder.appendingPathComponent(".done"), options: .atomic)
            NSApp.terminate(nil)
        } catch {
            NSLog("Documentation capture failed: %@", error.localizedDescription)
            exit(1)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        showLoadError(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        showLoadError(error)
    }

    private func showLoadError(_ error: Error) {
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        let alert = NSAlert(error: error)
        alert.beginSheetModal(for: window)
    }

    @MainActor private func verify() async {
        do {
            let script = """
            (() => {
                const slide = document.querySelector('.slide.active');
                const initial = location.hash;
                if (slide) document.body.dispatchEvent(new KeyboardEvent('keydown', {key:'ArrowRight', bubbles:true}));
                const advanced = location.hash !== initial;
                if (slide) document.body.dispatchEvent(new KeyboardEvent('keydown', {key:'Home', bubbles:true}));
                const controls = Array.from(document.querySelectorAll('[data-presentation-control]'));
                return JSON.stringify({ markedControlsHidden: controls.length > 0 && controls.every(el => getComputedStyle(el).display === 'none'), viewport: [innerWidth, innerHeight], slide: Boolean(slide), advanced,
                    clean: Boolean(document.getElementById('presentationmeld-slide-controls')),
                    assetsReady: Array.from(document.images).every(i => i.complete && i.naturalWidth > 0) });
            })()
            """
            surface.layoutSubtreeIfNeeded()
            let result = try await browser.evaluateJavaScript(script) as? String ?? "{}"
            let initial = window.frame
            let start = window.convertToBacking(browser.bounds).size
            toggleMaximize()
            let maximized = window.isMaximized && !window.styleMask.contains(.fullScreen)
            toggleMaximize()
            let restored = window.frame == initial
            let remainsBorderless = window.isBorderless && window.styleMask.contains(.resizable)
            let dragged = window.cornerFrame(from: initial, delta: CGPoint(x: 160, y: -90))
            window.setFrame(dragged, display: true)
            surface.layoutSubtreeIfNeeded()
            let resizeViewport = try await settledViewport()
            let resized = abs(window.frame.width - initial.width - 160) < 1 && resizeViewport == "[1920,1080]"
            var custom = preferences
            custom.resolution = Resolution(width: 1440, height: 900)
            apply(custom)
            surface.layoutSubtreeIfNeeded()
            let customViewport = try await settledViewport()
            let customWorked = customViewport == "[1440,900]"
            custom.resolution = .standard
            apply(custom)
            let report = """
            \(result)
            Backing: \(Int(start.width)) × \(Int(start.height))
            Maximize and restore: \(maximized && restored)
            Borderless drag geometry and viewport: \(remainsBorderless && resized)
            Custom resolution: \(customWorked)
            Resized viewport: \(resizeViewport ?? "unavailable")
            Custom viewport: \(customViewport ?? "unavailable")

            """
            let output = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("verification.txt")
            try report.write(to: output, atomically: true, encoding: .utf8)
        } catch {
            NSLog("Verification failed: %@", error.localizedDescription)
            exit(1)
        }
    }

    @MainActor private func settledViewport() async throws -> String? {
        try await browser.callAsyncJavaScript("""
            await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
            return JSON.stringify([innerWidth, innerHeight]);
            """, arguments: [:], contentWorld: .page) as? String
    }
}

let app = NSApplication.shared
let presenter = Presenter()
app.setActivationPolicy(.regular)
app.delegate = presenter
app.run()
