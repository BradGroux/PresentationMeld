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
        setupMenu()
        let configuration = WKWebViewConfiguration()
        configuration.preferences.isElementFullscreenEnabled = false
        configuration.userContentController.add(notesBridge, name: SlideNotesBridge.channel)
        configureSlideControls(in: configuration.userContentController)
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        notesBridge.enabled = preferences.presenterNotes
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
        for sessionWindow in [window, presenter.window, playlist.window].compactMap({ $0 }) {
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
            for sessionWindow in [window, presenter.window, playlist.window].compactMap({ $0 }) {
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

    @objc private func moveCueToCamera() {
        guard preferences.presenterNotes, currentFile != nil else { return }
        presenter.setExpanded(false)
        presenter.place(beside: window, displayID: "", useOtherDisplay: false, nearCamera: true)
        showPresenter(expanded: false)
    }

    @objc private func presenterDisplaysChanged() {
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
            rememberDeckLocation()
            playlist.window?.orderOut(nil)
            presenter.hide()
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
            notesBridge.enabled = next.presenterNotes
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
        let view = menu("View")
        add(view, "Show Full Transcript", #selector(toggleTranscript), "n", modifiers: [.command, .shift])
        add(view, "Show Compact Cue", #selector(toggleCompactCue), "c", modifiers: [.command, .shift])
        add(view, "Expand Presenter", #selector(togglePresenterMode), "c", modifiers: [.command, .option])
        add(view, "Move Cue to Camera", #selector(moveCueToCamera))
        add(view, "Start Presenter Timer", #selector(togglePresenterTimer))
        view.addItem(.separator())
        add(view, "Show Playlist", #selector(togglePlaylist), "l", modifiers: [.command, .shift])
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

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        window.title = webView.title.flatMap { $0.isEmpty ? nil : $0 } ?? "PresentationMeld"
        if window.isKeyWindow { window.makeFirstResponder(browser) }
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
                  presenter.progressText == "Slide 2/6", !presenter.timerIsRunning else {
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
            try DocumentationCapture.captureWindow(playlist.window, named: "playlist", in: folder)
            settings.update(preferences)
            try DocumentationCapture.captureWindow(settings.window, named: "settings", in: folder)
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
