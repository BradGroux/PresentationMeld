import AppKit

struct AnnotationToolbarLayout: Codable, Equatable {
    enum Orientation: Int, Codable { case horizontal, vertical }

    var orientation: Orientation = .horizontal
    var scale: CGFloat = 1

    static let minimumScale: CGFloat = 0.7
    static let maximumScale: CGFloat = 1.8
}

private final class AnnotationPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class InkSwatchButton: NSButton {
    var paint = AnnotationInk.white.paint { didSet { refreshAppearance() } }
    var swatchScale: CGFloat = 1 { didSet { refreshAppearance() } }

    // The swatch paints its entire bounds, including when it displays a checkmark.
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

    override var state: NSControl.StateValue { didSet { refreshAppearance() } }
    override var isEnabled: Bool { didSet { refreshAppearance() } }

    override func highlight(_ flag: Bool) {
        super.highlight(flag)
        refreshAppearance()
    }

    private func refreshAppearance() {
        let opacity: CGFloat = isEnabled ? (isHighlighted ? 0.75 : 1) : 0.4
        layer?.backgroundColor = paint.color.withAlphaComponent(opacity).cgColor
        layer?.cornerRadius = 5 * swatchScale
        contentTintColor = paint.contrastColor
        image = state == .on ? NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10 * swatchScale, weight: .semibold)) : nil
    }
}

final class AnnotationToolbar: NSWindowController {
    private let toolSize: CGFloat = 28
    private let rowSpacing: CGFloat = 4
    private let horizontalPadding: CGFloat = 8
    private let verticalPadding: CGFloat = 5
    private let cursor = NSButton()
    private var tools: [NSButton] = []
    private var colors: [InkSwatchButton] = []
    private let paletteButton = NSButton()
    private let width = NSPopUpButton()
    private let board = NSPopUpButton()
    private let undo = NSButton()
    private let redo = NSButton()
    private let clear = NSButton()
    private let visibility = NSButton()
    private let orientationButton = NSButton()
    private let close = NSButton()
    private var inkPalette = AnnotationPalette()
    private var controlSizes: [NSControl: (width: NSLayoutConstraint, height: NSLayoutConstraint, baseWidth: CGFloat)] = [:]
    private var decorations: [(CGFloat) -> Void] = []
    private var toolbarContent: NSStackView?
    private var designSize = NSSize.zero
    private var appliedScale: CGFloat?
    private(set) var layout = AnnotationToolbarLayout()
    var onLayoutChange: ((AnnotationToolbarLayout) -> Void)?
    private let onCommand: (AnnotationCommand) -> Void
    private let onHide: () -> Void
    var hasPlacedWindow = false

    init(onCommand: @escaping (AnnotationCommand) -> Void, onHide: @escaping () -> Void) {
        self.onCommand = onCommand
        self.onHide = onHide
        let panel = AnnotationPanel(contentRect: NSRect(x: 0, y: 0, width: 540, height: 44),
                                    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "Annotations"
        panel.level = .floating
        panel.collectionBehavior = [.fullScreenNone, .ignoresCycle]
        panel.hidesOnDeactivate = true
        panel.isExcludedFromWindowsMenu = true
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        super.init(window: panel)

        configure(cursor, symbol: "cursorarrow", label: "Cursor (Escape)", action: #selector(selectCursor), toggle: true)

        tools = AnnotationTool.allCases.map { tool in
            let button = NSButton()
            configure(button, symbol: tool.symbol, label: tool.title, action: #selector(selectTool(_:)), toggle: true)
            button.tag = tool.rawValue
            return button
        }
        colors = AnnotationPalette.defaultColors.indices.map { index in
            let button = InkSwatchButton()
            configure(button, image: NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil), label: "Ink swatch",
                      action: #selector(selectSwatch(_:)), width: 21, toggle: true)
            button.isBordered = false
            button.wantsLayer = true
            button.layer?.masksToBounds = true
            button.paint = AnnotationPalette.defaultColors[index]
            button.tag = index
            return button
        }

        configure(undo, symbol: "arrow.uturn.backward", label: "Undo annotation", action: #selector(undoAnnotation))
        configure(redo, symbol: "arrow.uturn.forward", label: "Redo annotation", action: #selector(redoAnnotation))
        configure(clear, symbol: "trash", label: "Clear slide annotations", action: #selector(clearAnnotations))
        configure(paletteButton, symbol: "paintpalette", label: "Edit selected swatch", action: #selector(showPalette(_:)))
        configure(visibility, symbol: "eye", label: "Hide annotations", action: #selector(toggleVisibility))
        configure(close, symbol: "xmark", label: "Hide annotation toolbar", action: #selector(dismiss))
        configure(orientationButton, symbol: "arrow.up.and.down", label: "Switch toolbar orientation",
                  action: #selector(toggleOrientation))
        width.addItems(withTitles: SlideAnnotationCanvas.widths.map { "\($0) px" })
        configure(width, label: "Annotation stroke width", width: 65, action: #selector(selectWidth))

        board.addItems(withTitles: AnnotationBoard.allCases.map(\.title))
        configure(board, label: "Annotation background", width: 102, action: #selector(selectBoard))
        rebuild()
        panel.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(onCommand:onHide:)") }

    func show(on screen: NSScreen?) {
        guard let panel = window else { return }
        if let screen, !hasPlacedWindow {
            let area = screen.visibleFrame
            let size = fittedSize(on: screen)
            let anchor = layout.orientation == .horizontal ?
                NSPoint(x: area.midX - size.width / 2, y: area.minY + size.height + 16) :
                NSPoint(x: area.maxX - size.width - 12, y: area.midY + size.height / 2)
            panel.setFrame(fittedFrame(at: anchor, on: screen), display: true)
            hasPlacedWindow = true
        } else {
            fitCurrentPosition()
        }
        panel.orderFrontRegardless()
    }

    func hide() { window?.orderOut(nil) }

    func restore(_ saved: AnnotationToolbarLayout) {
        layout = saved
        layout.scale = boundedScale(saved.scale)
        rebuild()
    }

    func setLayout(orientation: AnnotationToolbarLayout.Orientation) {
        guard layout.orientation != orientation else { return }
        layout.orientation = orientation
        layoutChanged()
    }

    func setSize(_ scale: CGFloat) {
        layout.scale = boundedScale(scale)
        fitCurrentPosition()
        onLayoutChange?(layout)
    }

    @objc func toggleOrientation() {
        setLayout(orientation: layout.orientation == .horizontal ? .vertical : .horizontal)
    }

    func fitCurrentPosition() {
        guard let panel = window else { return }
        let frame = panel.frame
        let newFrame = fittedFrame(at: NSPoint(x: frame.minX, y: frame.maxY), on: panel.screen)
        if newFrame != frame { panel.setFrame(newFrame, display: true) }
    }

    private func layoutChanged() {
        rebuild()
        onLayoutChange?(layout)
    }

    private func boundedScale(_ scale: CGFloat) -> CGFloat {
        max(AnnotationToolbarLayout.minimumScale, min(AnnotationToolbarLayout.maximumScale, scale))
    }

    private func fittedSize(on screen: NSScreen?) -> NSSize {
        guard designSize.width > 0, designSize.height > 0 else { return .zero }
        let scale = screen.map {
            min(layout.scale, $0.visibleFrame.width / designSize.width, $0.visibleFrame.height / designSize.height)
        } ?? layout.scale
        applyScale(scale)
        return paddedSize(at: scale)
    }

    private func paddedSize(at scale: CGFloat) -> NSSize {
        let size = toolbarContent?.fittingSize ?? .zero
        return NSSize(width: ceil(size.width + horizontalPadding * 2 * scale),
                      height: ceil(size.height + verticalPadding * 2 * scale))
    }

    private func fittedFrame(at topLeft: NSPoint, on screen: NSScreen?) -> NSRect {
        let size = fittedSize(on: screen)
        guard let area = screen?.visibleFrame else {
            return NSRect(x: topLeft.x, y: topLeft.y - size.height, width: size.width, height: size.height)
        }
        let x = max(area.minX, min(topLeft.x, area.maxX - size.width))
        let y = max(area.minY, min(topLeft.y - size.height, area.maxY - size.height))
        return NSRect(x: x, y: y, width: size.width, height: size.height)
    }

    private func resizedFrame(on screen: NSScreen?, from start: NSRect, delta: CGPoint) -> NSRect {
        let design = designSize
        guard design.width > 0, design.height > 0 else { return start }
        let change = (delta.x * design.width - delta.y * design.height) /
            (design.width * design.width + design.height * design.height)
        layout.scale = boundedScale(start.width / design.width + change)
        let frame = fittedFrame(at: NSPoint(x: start.minX, y: start.maxY), on: screen)
        if frame.width < design.width * layout.scale {
            layout.scale = boundedScale(frame.width / design.width)
        }
        onLayoutChange?(layout)
        return frame
    }

    func update(_ canvas: SlideAnnotationCanvas, palette: AnnotationPalette) {
        cursor.state = canvas.isDrawing ? .off : .on
        cursor.isEnabled = canvas.isReady
        for button in tools {
            button.state = canvas.isDrawing && button.tag == canvas.tool.rawValue ? .on : .off
            button.isEnabled = canvas.isReady
        }
        inkPalette = palette
        for (index, button) in colors.enumerated() {
            let paint = palette.colors[index]
            let name = AnnotationInk.allCases.first { $0.paint == paint }?.title
            button.paint = paint
            button.toolTip = name ?? "Color \(index + 1)"
            button.setAccessibilityLabel(name.map { "Color \(index + 1), \($0)" } ?? "Color \(index + 1)")
            button.state = index == palette.selectedIndex ? .on : .off
            button.isEnabled = canvas.isReady
        }
        paletteButton.isEnabled = canvas.isReady
        width.selectItem(at: SlideAnnotationCanvas.widths.firstIndex(of: canvas.width) ?? 0)
        width.isEnabled = canvas.isReady
        board.selectItem(at: canvas.board.rawValue)
        board.isEnabled = canvas.isReady
        undo.isEnabled = canvas.canUndo
        redo.isEnabled = canvas.canRedo
        clear.isEnabled = canvas.hasMarks
        let visibilityLabel = canvas.inkVisible ? "Hide annotations" : "Show annotations"
        visibility.image = NSImage(systemSymbolName: canvas.inkVisible ? "eye" : "eye.slash", accessibilityDescription: visibilityLabel)
        visibility.toolTip = visibilityLabel
        visibility.setAccessibilityLabel(visibilityLabel)
        visibility.isEnabled = canvas.isReady
    }

    private func rebuild() {
        guard let panel = window else { return }
        decorations.removeAll()
        appliedScale = nil
        let controls = tools + colors + [cursor, paletteButton, undo, redo, clear, visibility, orientationButton,
                                        close, width, board]
        for control in controls { control.removeFromSuperview() }

        let vertical = layout.orientation == .vertical
        let backgrounds = vertical ? ["Slide", "White", "Black"] : AnnotationBoard.allCases.map(\.title)
        for (index, title) in backgrounds.enumerated() { board.item(at: index)?.title = title }
        setIcon(on: orientationButton, symbol: vertical ? "arrow.left.and.right" : "arrow.up.and.down",
                label: vertical ? "Use horizontal layout" : "Use vertical layout")
        let drawingTools = [cursor] + tools

        let content: NSStackView
        if vertical {
            content = column([dragHandle(vertical: true), row([orientationButton, close]),
                              divider(vertical: false), grid(drawingTools + [paletteButton]),
                              divider(vertical: false), grid(colors.map(verticalSwatch)), width, board,
                              divider(vertical: false), grid([undo, redo, visibility, clear]),
                              spacer(width: 1, height: 7)])
        } else {
            let body = row([dragHandle(vertical: false), orientationButton, divider(vertical: true),
                            row(drawingTools, spacing: 2), divider(vertical: true),
                            row([paletteButton] + colors, spacing: 2), width, board,
                            divider(vertical: true), row([undo, redo, clear, visibility], spacing: 2), close])
            content = row([body, spacer(width: 12, height: 1)], spacing: 2)
        }
        let card = WindowCard(content, padding: 0)
        let horizontalPadding = self.horizontalPadding
        let verticalPadding = self.verticalPadding
        decorations.append { [weak card] scale in
            card?.setContentPadding(horizontal: horizontalPadding * scale, vertical: verticalPadding * scale)
        }
        let grip = resizeGrip()
        grip.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(grip)
        track(grip.trailingAnchor.constraint(equalTo: card.trailingAnchor), points: -2)
        track(grip.bottomAnchor.constraint(equalTo: card.bottomAnchor), points: -2)
        toolbarContent = content
        applyScale(1)
        designSize = paddedSize(at: 1)
        panel.contentView = card
        fitCurrentPosition()
    }

    // Resize native controls and Auto Layout spacing in points. Transformed view bounds can make
    // AppKit cells and layer-backed custom drawing use different coordinate systems.
    private func applyScale(_ scale: CGFloat) {
        guard scale != appliedScale else { return }
        appliedScale = scale
        for (control, size) in controlSizes {
            let vertical = layout.orientation == .vertical
            let baseWidth: CGFloat
            if vertical && (control === board || control === width) {
                baseWidth = 2 * toolSize + rowSpacing
            } else if vertical && control is InkSwatchButton {
                baseWidth = toolSize
            } else {
                baseWidth = size.baseWidth
            }
            size.width.constant = baseWidth * scale
            size.height.constant = (control is InkSwatchButton ? 20 : toolSize) * scale
            control.controlSize = scale < 0.9 ? .small : scale > 1.2 ? .large : .regular
            control.font = .systemFont(ofSize: 13 * scale)
            (control as? InkSwatchButton)?.swatchScale = scale
            control.needsDisplay = true
        }
        for resize in decorations { resize(scale) }
    }

    private func track(_ constraint: NSLayoutConstraint, points: CGFloat) {
        constraint.constant = points
        constraint.isActive = true
        decorations.append { constraint.constant = points * $0 }
    }

    private func resizeGrip() -> NSView {
        let grip = ResizeGrip(showsMark: true) { [weak self] panel, start, delta in
            self?.resizedFrame(on: panel.screen, from: start, delta: delta) ?? start
        }
        track(grip.widthAnchor.constraint(equalToConstant: 16), points: 16)
        track(grip.heightAnchor.constraint(equalToConstant: 16), points: 16)
        return grip
    }

    private func spacer(width: CGFloat, height: CGFloat) -> NSView {
        let view = NSView()
        track(view.widthAnchor.constraint(equalToConstant: width), points: width)
        track(view.heightAnchor.constraint(equalToConstant: height), points: height)
        return view
    }

    private func dragHandle(vertical: Bool) -> NSView {
        let grip = WindowDragHandle()
        let size = vertical ? NSSize(width: 34, height: 5) : NSSize(width: 6, height: 20)
        grip.image = NSImage(size: size, flipped: false) { rect in
            NSColor.secondaryLabelColor.withAlphaComponent(0.72).setFill()
            let radius = min(rect.width, rect.height) / 2
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        grip.toolTip = "Drag to move annotation toolbar"
        grip.setAccessibilityLabel("Move annotation toolbar")
        track(grip.widthAnchor.constraint(equalToConstant: 0), points: vertical ? 2 * toolSize + rowSpacing : 15)
        track(grip.heightAnchor.constraint(equalToConstant: 0), points: vertical ? 16 : toolSize)
        return grip
    }

    private func verticalSwatch(_ swatch: InkSwatchButton) -> NSView {
        let cell = NSView()
        track(cell.widthAnchor.constraint(equalToConstant: 0), points: toolSize)
        track(cell.heightAnchor.constraint(equalToConstant: 0), points: toolSize)
        cell.addSubview(swatch)
        swatch.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            swatch.centerXAnchor.constraint(equalTo: cell.centerXAnchor),
            swatch.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])
        return cell
    }

    private func grid(_ views: [NSView]) -> NSStackView {
        column(stride(from: 0, to: views.count, by: 2).map {
            row(Array(views[$0..<min(views.count, $0 + 2)]), spacing: rowSpacing)
        })
    }

    private func divider(vertical: Bool) -> NSView {
        let view = NSBox()
        view.boxType = .custom
        view.borderWidth = 0
        view.fillColor = .separatorColor
        track(view.widthAnchor.constraint(equalToConstant: 0), points: vertical ? 1 : 2 * toolSize + rowSpacing)
        track(view.heightAnchor.constraint(equalToConstant: 0), points: vertical ? 20 : 1)
        return view
    }

    private func row(_ views: [NSView], spacing: CGFloat = 4, alignment: NSLayoutConstraint.Attribute = .centerY) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.alignment = alignment
        stack.spacing = spacing
        decorations.append { stack.spacing = spacing * $0 }
        return stack
    }

    private func column(_ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .centerX
        let gap = rowSpacing
        stack.spacing = gap
        decorations.append { stack.spacing = gap * $0 }
        return stack
    }

    @discardableResult
    private func fixSize(of control: NSControl, width: CGFloat) -> NSLayoutConstraint {
        let constraint = control.widthAnchor.constraint(equalToConstant: width)
        let height = control.heightAnchor.constraint(equalToConstant: 28)
        NSLayoutConstraint.activate([constraint, height])
        controlSizes[control] = (constraint, height, width)
        return constraint
    }

    @discardableResult
    private func configure(_ picker: NSPopUpButton, label: String, width: CGFloat, action: Selector) -> NSLayoutConstraint {
        picker.controlSize = .regular
        picker.setAccessibilityLabel(label)
        picker.toolTip = label
        picker.target = self
        picker.action = action
        return fixSize(of: picker, width: width)
    }

    private func setIcon(on button: NSButton, symbol: String, label: String) {
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        button.toolTip = label
        button.setAccessibilityLabel(label)
    }

    private func configure(_ button: NSButton, symbol: String, label: String, action: Selector, toggle: Bool = false) {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        configure(button, image: image, label: label, action: action, toggle: toggle)
    }

    private func configure(_ button: NSButton, image: NSImage?, label: String, action: Selector,
                           width: CGFloat = 28, toggle: Bool = false) {
        button.image = image
        button.imagePosition = image == nil ? .noImage : .imageOnly
        if image == nil { button.title = label }
        button.bezelStyle = .rounded
        button.controlSize = .regular
        button.setButtonType(toggle ? .pushOnPushOff : .momentaryPushIn)
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.target = self
        button.action = action
        fixSize(of: button, width: width)
    }

    @objc private func dismiss() { onHide() }
    @objc private func selectCursor() { onCommand(.cursor) }
    @objc private func toggleVisibility() { onCommand(.hide) }
    @objc private func undoAnnotation() { onCommand(.undo) }
    @objc private func redoAnnotation() { onCommand(.redo) }
    @objc private func clearAnnotations() { onCommand(.clear) }
    @objc private func selectCustomColor() { onCommand(.customColor) }

    @objc private func showPalette(_ button: NSButton) {
        let point = NSPoint(x: button.bounds.minX, y: button.isFlipped ? button.bounds.maxY : button.bounds.minY)
        makePaletteMenu().popUp(positioning: nil, at: point, in: button)
    }

    func makePaletteMenu() -> NSMenu {
        let menu = NSMenu()
        let heading = menu.addItem(withTitle: "Replace Color \(inkPalette.selectedIndex + 1)", action: nil, keyEquivalent: "")
        heading.isEnabled = false
        menu.addItem(.separator())
        for ink in AnnotationInk.allCases {
            let item = menu.addItem(withTitle: ink.title, action: #selector(replaceSwatch(_:)), keyEquivalent: "")
            item.target = self
            item.tag = ink.rawValue
            item.image = ink.swatch
            item.state = ink.paint == inkPalette.selectedColor ? .on : .off
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Custom Color…", action: #selector(selectCustomColor), keyEquivalent: "").target = self
        return menu
    }

    @objc private func selectTool(_ button: NSButton) {
        if let tool = AnnotationTool(rawValue: button.tag) { onCommand(.tool(tool)) }
    }

    @objc private func selectSwatch(_ button: NSButton) { onCommand(.swatch(button.tag)) }

    @objc private func replaceSwatch(_ item: NSMenuItem) {
        if let ink = AnnotationInk(rawValue: item.tag) { onCommand(.ink(ink)) }
    }

    @objc private func selectWidth() {
        let index = width.indexOfSelectedItem
        if SlideAnnotationCanvas.widths.indices.contains(index) { onCommand(.width(SlideAnnotationCanvas.widths[index])) }
    }

    @objc private func selectBoard() {
        if let board = AnnotationBoard(rawValue: board.indexOfSelectedItem) { onCommand(.board(board)) }
    }
}

private extension AnnotationTool {
    var symbol: String {
        switch self {
        case .pen: return "pencil"
        case .highlighter: return "highlighter"
        case .line: return "line.diagonal"
        case .rectangle: return "rectangle"
        case .ellipse: return "oval"
        case .arrow: return "arrow.up.right"
        case .text: return "textformat"
        case .laser: return "scope"
        case .select: return "rectangle.dashed"
        case .eraser: return "eraser"
        }
    }
}
