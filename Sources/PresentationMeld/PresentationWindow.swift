import AppKit
import WebKit

struct Resolution: Equatable {
    let width: Int
    let height: Int

    static let standard = Resolution(width: 1920, height: 1080)
    static let presets = [
        Resolution(width: 1280, height: 720), standard,
        Resolution(width: 2560, height: 1440), Resolution(width: 3840, height: 2160)
    ]
    static let limits = 160...8192

    var size: CGSize { CGSize(width: width, height: height) }
    var label: String { "\(width) × \(height)" }
    var isValid: Bool { Self.limits.contains(width) && Self.limits.contains(height) }

    func scale(toFit bounds: CGSize) -> CGFloat {
        min(bounds.width / size.width, bounds.height / size.height)
    }

    func scaled(by scale: CGFloat) -> CGSize {
        CGSize(width: size.width * scale, height: size.height * scale)
    }
}

final class PresentationWindow: NSWindow {
    static let framed: StyleMask = [.titled, .closable, .miniaturizable, .resizable]
    static let borderless: StyleMask = [.borderless, .resizable]
    private var frameBeforeMaximize: NSRect?
    private var maximizedFrame: NSRect?
    var handleAnnotationKey: ((UInt16) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    var isBorderless: Bool { !styleMask.contains(.titled) }
    var display: NSScreen? { screen ?? NSScreen.main }
    var isMaximized: Bool {
        guard let maximizedFrame else { return false }
        return abs(frame.minX - maximizedFrame.minX) < 1 && abs(frame.minY - maximizedFrame.minY) < 1
            && abs(frame.width - maximizedFrame.width) < 1 && abs(frame.height - maximizedFrame.height) < 1
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown,
           event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
           handleAnnotationKey?(event.keyCode) == true { return }
        if isBorderless && event.type == .leftMouseDown && event.modifierFlags.contains(.option) {
            performDrag(with: event)
            return
        }
        super.sendEvent(event)
    }

    func setBorderless(_ borderless: Bool) {
        guard isBorderless != borderless else { return }
        let content = contentRect(forFrameRect: frame)
        styleMask = borderless ? Self.borderless : Self.framed
        hasShadow = !borderless
        frameBeforeMaximize = nil
        maximizedFrame = nil
        setFrame(frameRect(forContentRect: content), display: true)
    }

    func sizeToPixels(_ resolution: Resolution) {
        guard let display else { return }
        frameBeforeMaximize = nil
        maximizedFrame = nil
        setFrame(fittedFrame(resolution, on: display, actualPixels: true), display: true)
    }

    func toggleMaximize(_ resolution: Resolution) {
        guard let display else { return }
        if isMaximized, let previous = frameBeforeMaximize {
            frameBeforeMaximize = nil
            maximizedFrame = nil
            setFrame(previous, display: true)
            return
        }
        frameBeforeMaximize = frame
        setFrame(fittedFrame(resolution, on: display, actualPixels: false), display: true)
        maximizedFrame = frame
    }

    private func fittedFrame(_ resolution: Resolution, on screen: NSScreen, actualPixels: Bool) -> NSRect {
        let usable = screen.visibleFrame
        let available = contentRect(forFrameRect: usable).size
        let scaleToFit = resolution.scale(toFit: available)
        let scale = actualPixels ? min(1 / screen.backingScaleFactor, scaleToFit) : scaleToFit
        let size = resolution.scaled(by: scale)
        var target = frameRect(forContentRect: NSRect(origin: .zero, size: size))
        target.origin = CGPoint(x: usable.midX - target.width / 2, y: usable.midY - target.height / 2)
        return target
    }

    func cornerFrame(from start: NSRect, delta: CGPoint) -> NSRect {
        let ratio = contentAspectRatio.width / contentAspectRatio.height
        // Project the pointer's movement onto the aspect-ratio diagonal.
        let change = (delta.x - delta.y / ratio) / (1 + 1 / (ratio * ratio))
        let width = max(minSize.width, start.width + change)
        let height = width / ratio
        return NSRect(x: start.minX, y: start.maxY - height, width: width, height: height)
    }
}

final class PresentationSurface: NSView {
    let browser: WKWebView
    let annotations = SlideAnnotationCanvas()
    private let grip = ResizeGrip { window, start, delta in
        (window as? PresentationWindow)?.cornerFrame(from: start, delta: delta) ?? start
    }
    var resolution: Resolution {
        didSet { needsLayout = true }
    }

    init(browser: WKWebView, resolution: Resolution) {
        self.browser = browser
        self.resolution = resolution
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        addSubview(browser)
        annotations.wantsLayer = true
        addSubview(annotations)
        addSubview(grip)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(browser:resolution:)") }

    override func layout() {
        super.layout()
        guard bounds.width > 0, bounds.height > 0 else { return }
        let scale = resolution.scale(toFit: bounds.size)
        let size = resolution.scaled(by: scale)
        browser.frame = NSRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                               width: size.width, height: size.height)
        annotations.frame = browser.frame
        if browser.pageZoom != scale { browser.pageZoom = scale }
        grip.frame = NSRect(x: bounds.maxX - 16, y: 0, width: 16, height: 16)
        grip.isHidden = (window as? PresentationWindow)?.isBorderless != true
        window?.invalidateCursorRects(for: grip)
    }
}

final class ResizeGrip: NSView {
    private var initialFrame = NSRect.zero
    private var initialPointer = NSPoint.zero
    private let adjustFrame: (NSWindow, NSRect, CGPoint) -> NSRect
    private let showsMark: Bool

    init(showsMark: Bool = false, adjustFrame: @escaping (NSWindow, NSRect, CGPoint) -> NSRect) {
        self.adjustFrame = adjustFrame
        self.showsMark = showsMark
        super.init(frame: .zero)
        if showsMark { toolTip = "Drag to resize" }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(showsMark:adjustFrame:)") }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard showsMark else { return }
        NSColor.secondaryLabelColor.setStroke()
        let marks = NSBezierPath()
        marks.lineWidth = 1
        marks.move(to: NSPoint(x: 4, y: 3))
        marks.line(to: NSPoint(x: 12, y: 11))
        marks.move(to: NSPoint(x: 8, y: 3))
        marks.line(to: NSPoint(x: 12, y: 7))
        marks.stroke()
    }

    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        if #available(macOS 15.0, *) {
            addCursorRect(bounds, cursor: .frameResize(position: .bottomRight, directions: .all))
        } else {
            addCursorRect(bounds, cursor: .resizeLeftRight)
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        initialFrame = window.frame
        initialPointer = window.convertPoint(toScreen: event.locationInWindow)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }
        let pointer = window.convertPoint(toScreen: event.locationInWindow)
        let delta = CGPoint(x: pointer.x - initialPointer.x, y: pointer.y - initialPointer.y)
        window.setFrame(adjustFrame(window, initialFrame, delta), display: true)
    }
}
