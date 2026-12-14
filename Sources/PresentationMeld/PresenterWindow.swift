import AppKit

private final class PresenterPanel: NSPanel {
    var onNavigate: ((String) -> Void)?
    var handleAnnotationKey: ((UInt16) -> Bool)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if event.type == .keyDown, modifiers.isEmpty {
            if handleAnnotationKey?(event.keyCode) == true { return }
            let key = event.charactersIgnoringModifiers?.unicodeScalars.first?.value
            if key == UInt32(NSLeftArrowFunctionKey) {
                onNavigate?("ArrowLeft")
                return
            }
            if key == UInt32(NSRightArrowFunctionKey) {
                onNavigate?("ArrowRight")
                return
            }
        }
        super.sendEvent(event)
    }
}

final class WindowDragHandle: NSImageView {
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
}

final class PresenterWindow: NSWindowController {
    private let compactHeight: CGFloat = 44
    private let minimumWidth: CGFloat = 300
    private let minimumExpandedHeight: CGFloat = 165
    private let progress = NSTextField(labelWithString: "Presenter")
    private let clock = NSTextField(labelWithString: "00:00")
    private let timerButton = NSButton()
    private var compactPreview = "No transcript on this slide"
    private let preview = NSTextField(labelWithString: "No transcript on this slide")
    private let heading = NSTextField(labelWithString: "Presenter")
    private let transcript = NSTextView()
    private let details = NSScrollView()
    private let expand = NSButton()
    var handleAnnotationKey: ((UInt16) -> Bool)? {
        didSet { (window as? PresenterPanel)?.handleAnnotationKey = handleAnnotationKey }
    }
    private var timer: Timer?
    private var startedAt: TimeInterval?
    private let onHide: () -> Void
    private(set) var isExpanded = false
    private(set) var expandedHeight: CGFloat = 340
    var hasPlacedWindow = false
    var transcriptText: String { transcript.string }
    var progressText: String { progress.stringValue }
    var timerIsRunning: Bool { startedAt != nil }

    init(onHide: @escaping () -> Void, onNavigate: @escaping (String) -> Void) {
        self.onHide = onHide
        let panel = PresenterPanel(contentRect: NSRect(x: 0, y: 0, width: 540, height: compactHeight),
                                   styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        panel.title = "Presenter"
        panel.onNavigate = onNavigate
        panel.level = .floating
        panel.collectionBehavior = [.fullScreenNone, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isExcludedFromWindowsMenu = true
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.isMovableByWindowBackground = true
        super.init(window: panel)

        progress.font = .systemFont(ofSize: 12, weight: .semibold)
        progress.textColor = .secondaryLabelColor
        clock.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        clock.textColor = .secondaryLabelColor
        clock.setAccessibilityLabel("Elapsed time")
        for label in [progress, clock] {
            label.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        preview.font = .systemFont(ofSize: 14, weight: .medium)
        preview.lineBreakMode = .byTruncatingTail
        preview.setContentHuggingPriority(.defaultLow - 1, for: .horizontal)
        preview.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        configure(expand, action: #selector(toggleExpanded))
        let hide = NSButton()
        configure(hide, action: #selector(dismiss))
        setIcon(on: hide, symbol: "xmark", label: "Hide Presenter")
        let grip = WindowDragHandle()
        grip.image = NSImage(systemSymbolName: "line.3.horizontal", accessibilityDescription: "Drag to move Presenter")
        grip.contentTintColor = .secondaryLabelColor
        grip.toolTip = "Drag to move Presenter"
        grip.widthAnchor.constraint(equalToConstant: 18).isActive = true
        grip.heightAnchor.constraint(equalToConstant: 22).isActive = true
        timerButton.controlSize = .small
        timerButton.bezelStyle = .rounded
        timerButton.target = self
        timerButton.action = #selector(toggleTimer)
        timerButton.setContentHuggingPriority(.required, for: .horizontal)
        timerButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        updateTimerButton()
        let row = NSStackView(views: [grip, progress, clock, timerButton, preview, expand, hide])
        row.alignment = .centerY
        row.spacing = 10

        heading.font = .systemFont(ofSize: 16, weight: .semibold)
        heading.lineBreakMode = .byTruncatingTail
        transcript.isEditable = false
        transcript.isRichText = false
        transcript.font = .systemFont(ofSize: 18)
        transcript.drawsBackground = false
        transcript.textContainerInset = NSSize(width: 0, height: 5)
        transcript.isVerticallyResizable = true
        transcript.autoresizingMask = [.width]
        transcript.textContainer?.widthTracksTextView = true
        transcript.setAccessibilityLabel("Slide transcript")
        details.documentView = transcript
        details.hasVerticalScroller = true
        details.drawsBackground = false

        let stack = NSStackView(views: [row, heading, details])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        row.heightAnchor.constraint(equalToConstant: 22).isActive = true
        for view in [row, heading, details] {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        let card = WindowCard(stack, padding: 10)
        card.layer?.cornerRadius = 14
        let resizeGrip = ResizeGrip(showsMark: true) { window, start, delta in
            let width = max(window.minSize.width, min(start.width + delta.x, window.maxSize.width))
            let height = max(window.minSize.height, min(start.height - delta.y, window.maxSize.height))
            return NSRect(x: start.minX, y: start.maxY - height, width: width, height: height)
        }
        resizeGrip.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(resizeGrip)
        NSLayoutConstraint.activate([
            resizeGrip.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -2),
            resizeGrip.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -2),
            resizeGrip.widthAnchor.constraint(equalToConstant: 16),
            resizeGrip.heightAnchor.constraint(equalToConstant: 16)
        ])
        panel.contentView = card
        refreshLayout()
        updateSizeLimits()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(onHide:onNavigate:)") }

    func update(_ notes: SlideNotes?) {
        if let number = notes?.number, let count = notes?.count {
            progress.stringValue = "Slide \(number)/\(count)"
        } else {
            progress.stringValue = "Presenter"
        }
        let title = notes?.title ?? ""
        let text = notes?.text ?? ""
        heading.stringValue = title.isEmpty ? "Presenter" : title
        transcript.string = text.isEmpty ? "No transcript on this slide." : text
        transcript.scrollToBeginningOfDocument(nil)
        let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init)
        compactPreview = firstLine ?? (title.isEmpty ? "No transcript on this slide" : title)
        preview.stringValue = isExpanded ? "" : compactPreview
    }

    func show(beside slides: NSWindow, displayID: String, useOtherDisplay: Bool) {
        if !hasPlacedWindow { place(beside: slides, displayID: displayID, useOtherDisplay: useOtherDisplay) }
        window?.orderFrontRegardless()
    }

    func place(beside slides: NSWindow, displayID: String, useOtherDisplay: Bool, nearCamera: Bool = false) {
        let slideScreen = slides.screen ?? NSScreen.main
        let other = NSScreen.screens.first { $0.presentationDisplayID != slideScreen?.presentationDisplayID }
        let camera = NSScreen.screens.first { $0.isBuiltInDisplay && $0.safeAreaInsets.top > 0 } ??
            NSScreen.screens.first(where: \.isBuiltInDisplay)
        let automatic = !isExpanded || nearCamera ? camera : (useOtherDisplay ? other : nil)
        guard let window, let screen = NSScreen.presentationDisplay(for: displayID) ?? automatic ?? slideScreen else { return }
        let visible = screen.visibleFrame
        let safeTop = min(visible.maxY, screen.frame.maxY - screen.safeAreaInsets.top)
        let centered = nearCamera || !isExpanded || screen != slideScreen
        let x = centered ? visible.midX - window.frame.width / 2 : slides.frame.maxX + 12
        let proposedX = x + window.frame.width <= visible.maxX ? x : slides.frame.minX - window.frame.width - 12
        let anchor = NSPoint(x: proposedX, y: safeTop - 8)
        resize(from: anchor, on: screen)
        hasPlacedWindow = true
    }

    func hide() { window?.orderOut(nil) }

    func restoreMode(expanded: Bool, height: CGFloat) {
        expandedHeight = max(minimumExpandedHeight, height)
        setExpanded(expanded)
    }

    func setExpanded(_ expanded: Bool) {
        guard let window, isExpanded != expanded else { return }
        if isExpanded { expandedHeight = window.frame.height }
        let anchor = NSPoint(x: window.frame.minX, y: window.frame.maxY)
        isExpanded = expanded
        refreshLayout()
        updateSizeLimits()
        resize(from: anchor, on: hasPlacedWindow ? window.screen : nil)
    }

    private func resize(from anchor: NSPoint, on screen: NSScreen?) {
        guard let window else { return }
        let height = isExpanded ? expandedHeight : compactHeight
        guard let screen else {
            window.setFrame(NSRect(x: anchor.x, y: anchor.y - height, width: window.frame.width, height: height), display: true)
            return
        }
        let visible = screen.visibleFrame
        let width = min(window.frame.width, visible.width)
        let fittedHeight = min(height, visible.height)
        let x = max(visible.minX, min(anchor.x, visible.maxX - width))
        let y = max(visible.minY, min(anchor.y, visible.maxY) - fittedHeight)
        window.setFrame(NSRect(x: x, y: y, width: width, height: fittedHeight), display: true)
    }

    private func updateSizeLimits() {
        let unconstrained: CGFloat = 32_768
        if isExpanded { window?.maxSize = NSSize(width: unconstrained, height: unconstrained) }
        window?.minSize = NSSize(width: minimumWidth, height: isExpanded ? minimumExpandedHeight : compactHeight)
        if !isExpanded { window?.maxSize = NSSize(width: unconstrained, height: compactHeight) }
    }

    @objc func toggleExpanded() { setExpanded(!isExpanded) }

    @objc private func dismiss() { onHide() }

    private func refreshLayout() {
        heading.isHidden = !isExpanded
        details.isHidden = !isExpanded
        preview.stringValue = isExpanded ? "" : compactPreview
        setIcon(on: expand, symbol: isExpanded ? "chevron.up" : "chevron.down",
                label: isExpanded ? "Use Compact Cue" : "Show Full Transcript")
    }

    @objc func toggleTimer() {
        if timerIsRunning {
            updateClock()
            timer?.invalidate()
            timer = nil
            startedAt = nil
        } else {
            startedAt = ProcessInfo.processInfo.systemUptime
            updateClock()
            let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.updateClock() }
            timer.tolerance = 0.1
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
        updateTimerButton()
    }

    private func updateTimerButton() {
        timerButton.title = timerIsRunning ? "Stop" : "Start"
        timerButton.setAccessibilityLabel(timerIsRunning ? "Stop timer" : "Start timer")
    }

    private func updateClock() {
        guard let startedAt else { return }
        let seconds = Int(ProcessInfo.processInfo.systemUptime - startedAt)
        clock.stringValue = String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private func configure(_ button: NSButton, action: Selector) {
        button.target = self
        button.action = action
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.widthAnchor.constraint(equalToConstant: 22).isActive = true
        button.heightAnchor.constraint(equalToConstant: 22).isActive = true
    }

    private func setIcon(on button: NSButton, symbol: String, label: String) {
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        button.toolTip = label
        button.setAccessibilityLabel(label)
    }
}
