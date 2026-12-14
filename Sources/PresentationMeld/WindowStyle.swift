import AppKit

enum WindowStyle {
    static let background = color(light: 0xEDF1F8, dark: 0x171D2C)
    static let surface = color(light: 0xFFFFFF, dark: 0x222B40)
    static let outline = color(light: 0xCDD6E6, dark: 0x3B4862)
    static let secondaryAction = color(light: 0xE3EAF8, dark: 0x344260)
    static let primaryAction = color(light: 0x4E50B7, dark: 0x615AC6)

    static func apply(to window: NSWindow) {
        window.backgroundColor = background
        window.titlebarAppearsTransparent = true
    }

    static func button(_ title: String, symbol: String? = nil, primary: Bool = false,
                       accentColor: NSColor? = nil, target: AnyObject, action: Selector) -> NSButton {
        let button = WindowActionButton(frame: .zero)
        button.title = title
        button.target = target
        button.action = action
        button.usesAccent = primary
        button.accentColor = accentColor
        button.setButtonType(.momentaryPushIn)
        button.isBordered = false
        button.contentTintColor = primary ? .white : .labelColor
        button.focusRingType = .exterior
        button.font = .systemFont(ofSize: NSFont.systemFontSize, weight: primary ? .semibold : .medium)
        if let symbol, let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            button.image = icon.withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))
            button.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
            button.imageHugsTitle = true
        }
        return button
    }

    private static func color(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        }
    }
}

private final class WindowActionButton: NSButton {
    var usesAccent = false
    var accentColor: NSColor?

    override var intrinsicContentSize: NSSize {
        let natural = super.intrinsicContentSize
        return NSSize(width: max(30, natural.width + 18), height: max(29, natural.height + 8))
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        let background = usesAccent ? (accentColor ?? WindowStyle.primaryAction) : WindowStyle.secondaryAction
        let fill = isHighlighted ? background.blended(withFraction: 0.18, of: .black) ?? background : background
        fill.withAlphaComponent(isEnabled ? 1 : 0.4).setFill()
        shape.fill()
        if !usesAccent {
            WindowStyle.outline.withAlphaComponent(isEnabled ? 1 : 0.4).setStroke()
            shape.stroke()
        }
        super.draw(dirtyRect)
    }

    override func highlight(_ flag: Bool) {
        super.highlight(flag)
        needsDisplay = true
    }

    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
    }
}

final class WindowCard: NSView {
    private var contentMargins: [NSLayoutConstraint] = []

    init(_ content: NSView, padding: CGFloat = 14) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.borderWidth = 1
        layer?.masksToBounds = true
        updateColors()

        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        contentMargins = [
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
            content.topAnchor.constraint(equalTo: topAnchor, constant: padding),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding)
        ]
        NSLayoutConstraint.activate(contentMargins)
    }

    func setContentPadding(horizontal: CGFloat, vertical: CGFloat) {
        for (constraint, value) in zip(contentMargins, [horizontal, -horizontal, vertical, -vertical]) {
            constraint.constant = value
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(_:padding:)") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = WindowStyle.surface.cgColor
            layer?.borderColor = WindowStyle.outline.cgColor
        }
    }
}
