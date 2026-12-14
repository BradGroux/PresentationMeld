import AppKit

final class SlideAnnotationCanvas: NSView, NSTextViewDelegate {
    static let widths = [2, 4, 8, 16, 32, 64]

    private var histories: [String: AnnotationHistory] = [:]
    private var currentSlide: String?
    private var draft: SlideMark?
    private var dragStart: CGPoint?
    private var resizing = false
    private var clickCandidate: Int?
    private var selectedIndex: Int?
    private var editingText: (view: NSTextView, mark: SlideMark, index: Int?)?
    private weak var textReturnResponder: NSResponder?
    private var erased: Set<Int> = []
    private var laserTrail: [CGPoint] = []
    private var hasGesture = false
    private var history: AnnotationHistory { currentSlide.flatMap { histories[$0] } ?? AnnotationHistory() }

    var onChange: (() -> Void)?
    var tool: AnnotationTool = .pen {
        didSet {
            if tool != oldValue {
                finishTextEditing(commit: true)
                cancelGesture()
                selectedIndex = nil
            }
            refresh()
        }
    }
    private(set) var paint = AnnotationPalette().selectedColor
    private(set) var width = 8
    private(set) var isDrawing = false
    private(set) var inkVisible = true
    var isReady: Bool { currentSlide != nil }
    var slideIdentity: String? { currentSlide }
    var isEditingText: Bool { editingText != nil }
    var hasMarks: Bool { !history.current.marks.isEmpty }
    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }
    var board: AnnotationBoard { history.current.board }
    var session: SlideAnnotationSession {
        SlideAnnotationSession(slides: histories.mapValues(\.current).filter { $0.value != SlideMarkup() })
    }

    override var isFlipped: Bool { true }

    func setSlide(_ slide: String?) {
        guard currentSlide != slide else { return }
        finishTextEditing(commit: true)
        currentSlide = slide
        selectedIndex = nil
        cancelGesture()
        if slide == nil { isDrawing = false }
        refresh()
    }

    func resetDocument() {
        finishTextEditing(commit: false)
        histories.removeAll()
        setSlide(nil)
        inkVisible = true
    }

    func restore(_ session: SlideAnnotationSession) {
        finishTextEditing(commit: false)
        cancelGesture()
        selectedIndex = nil
        histories = session.slides.mapValues { AnnotationHistory(current: $0) }
        inkVisible = true
        refresh()
    }

    func setDrawing(_ enabled: Bool) {
        guard isReady, isDrawing != enabled else { return }
        isDrawing = enabled
        if enabled { inkVisible = true }
        else { finishTextEditing(commit: true); cancelGesture(); selectedIndex = nil }
        refresh()
    }

    func toggleInkVisibility() {
        if inkVisible { setDrawing(false) }
        inkVisible.toggle()
        refresh()
    }

    func setPaint(_ value: AnnotationPaint) {
        paint = value
        if let selectedIndex { edit { $0.marks[selectedIndex].paint = value } }
        else { refresh() }
    }

    func setWidth(_ value: Int) {
        width = value
        if let selectedIndex { edit { $0.marks[selectedIndex].width = value } }
        else { refresh() }
    }

    func setBoard(_ value: AnnotationBoard) {
        inkVisible = true
        edit { $0.board = value }
    }

    func undo() { navigateHistory { $0.undo() } }
    func redo() { navigateHistory { $0.redo() } }

    private func navigateHistory(_ action: (inout AnnotationHistory) -> Void) {
        finishTextEditing(commit: true)
        guard let currentSlide, var history = histories[currentSlide] else { return }
        cancelGesture()
        selectedIndex = nil
        action(&history)
        histories[currentSlide] = history
        refresh()
    }

    func clear() {
        finishTextEditing(commit: false)
        cancelGesture()
        selectedIndex = nil
        edit { $0.marks.removeAll() }
    }

    @discardableResult
    func deleteSelection() -> Bool {
        guard isDrawing, let selectedIndex else { return false }
        self.selectedIndex = nil
        cancelGesture()
        edit { $0.marks.remove(at: selectedIndex) }
        return true
    }

    private func edit(_ change: (inout SlideMarkup) -> Void) {
        guard let currentSlide else { return }
        var history = self.history
        let before = history.current
        change(&history.current)
        history.record(before: before)
        histories[currentSlide] = history
        refresh()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        positionTextEditor()
        needsDisplay = true
    }

    override func hitTest(_ point: NSPoint) -> NSView? { isDrawing ? super.hitTest(point) : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { isDrawing }

    override func resetCursorRects() {
        if isDrawing { addCursorRect(bounds, cursor: tool == .select ? .openHand : .crosshair) }
    }

    override func mouseDown(with event: NSEvent) {
        guard isDrawing, let point = normalizedPoint(for: event) else { return }
        if isEditingText {
            finishTextEditing(commit: true)
            return
        }
        cancelGesture()
        hasGesture = true
        if tool != .eraser && tool != .laser {
            let marks = history.current.marks
            let hit = mark(at: point, includeInterior: true)
            if event.clickCount == 2, let hit, marks[hit].tool == .text {
                beginTextEditing(marks[hit], index: hit)
                return
            }
            if let selectedIndex, let handle = resizeHandle(for: marks[selectedIndex]),
               handle.insetBy(dx: -4, dy: -4).contains(scale(point, to: bounds.size)) {
                dragStart = point
                resizing = true
                return
            }
            if tool == .select || (hit != nil && selectedIndex == hit) {
                selectedIndex = hit
                dragStart = hit == nil ? nil : point
                needsDisplay = true
                return
            }
            if tool != .text { clickCandidate = hit }
        }
        switch tool {
        case .select:
            break
        case .eraser:
            if let index = mark(at: point) { erased.insert(index) }
        case .laser:
            laserTrail = [point]
        case .text:
            if let hit = mark(at: point, includeInterior: true) {
                selectedIndex = hit
            } else {
                let anchor = CGPoint(x: min(point.x, 0.9), y: min(point.y, 0.94))
                beginTextEditing(SlideMark(tool: .text, paint: paint, width: width, points: [anchor],
                                           textBoxWidth: min(0.34, 1 - anchor.x)), index: nil)
            }
        default:
            draft = SlideMark(tool: tool, paint: paint, width: width, points: [point])
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDrawing, hasGesture, let point = normalizedPoint(for: event) else { return }
        if let dragStart, let selectedIndex {
            var mark = history.current.marks[selectedIndex]
            let delta = CGPoint(x: point.x - dragStart.x, y: point.y - dragStart.y)
            if resizing { resize(&mark, by: delta) }
            else { mark.points = mark.points.map { CGPoint(x: $0.x + delta.x, y: $0.y + delta.y) } }
            draft = mark
            needsDisplay = true
            return
        }
        switch tool {
        case .select:
            break
        case .eraser:
            if let index = mark(at: point) { erased.insert(index) }
        case .laser:
            laserTrail.append(point)
            if laserTrail.count > 18 { laserTrail.removeFirst() }
        case .pen, .highlighter:
            if draft?.points.last != point { draft?.points.append(point) }
        case .line, .rectangle, .ellipse, .arrow:
            if draft?.points.count == 2 { draft?.points[1] = point }
            else if draft?.points.last != point { draft?.points.append(point) }
        case .text:
            break
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard hasGesture else { return }
        if dragStart != nil || draft != nil { mouseDragged(with: event) }
        let transforming = dragStart != nil
        let finished = draft
        let removed = erased
        let tapped = clickCandidate.flatMap { finished?.points.count == 1 ? $0 : nil }
        cancelGesture()
        if let tapped {
            selectedIndex = tapped
        } else if let finished {
            if let selectedIndex, transforming {
                edit { $0.marks[selectedIndex] = finished }
            } else if finished.points.count > 1 || finished.tool == .pen || finished.tool == .highlighter {
                selectedIndex = nil
                edit { $0.marks.append(finished) }
            }
        } else if !removed.isEmpty {
            edit { $0.marks = $0.marks.enumerated().filter { !removed.contains($0.offset) }.map(\.element) }
        }
        needsDisplay = true
    }

    private func cancelGesture() {
        hasGesture = false
        draft = nil
        dragStart = nil
        resizing = false
        clickCandidate = nil
        erased.removeAll()
        laserTrail.removeAll()
    }

    private func beginTextEditing(_ mark: SlideMark, index: Int?) {
        guard let window else { return }
        cancelGesture()
        selectedIndex = index
        let editor = NSTextView(frame: .zero)
        editor.delegate = self
        editor.isRichText = false
        editor.allowsUndo = true
        editor.isVerticallyResizable = false
        editor.isHorizontallyResizable = false
        editor.textContainerInset = NSSize(width: 2, height: 1)
        editor.textContainer?.lineFragmentPadding = 0
        editor.textContainer?.widthTracksTextView = true
        editor.drawsBackground = true
        editor.backgroundColor = mark.paint.contrastColor.withAlphaComponent(0.85)
        editor.textColor = mark.paint.color
        editor.insertionPointColor = mark.paint.color
        editor.wantsLayer = true
        editor.layer?.borderColor = mark.paint.color.withAlphaComponent(0.85).cgColor
        editor.layer?.borderWidth = 1
        editor.setAccessibilityLabel("Annotation text on slide")
        editor.string = mark.text
        editingText = (editor, mark, index)
        textReturnResponder = window.firstResponder
        addSubview(editor)
        positionTextEditor()
        window.makeFirstResponder(editor)
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        needsDisplay = true
    }

    @discardableResult
    func finishTextEditing(commit: Bool) -> Bool {
        guard let editingText else { return false }
        self.editingText = nil
        editingText.view.removeFromSuperview()
        window?.makeFirstResponder(textReturnResponder)
        textReturnResponder = nil
        let text = editingText.view.string.trimmingCharacters(in: .whitespacesAndNewlines)
        if commit && !text.isEmpty {
            var mark = editingText.mark
            mark.text = text
            edit {
                if let index = editingText.index {
                    $0.marks[index] = mark
                    selectedIndex = index
                } else {
                    $0.marks.append(mark)
                    selectedIndex = $0.marks.count - 1
                }
            }
        }
        needsDisplay = true
        return true
    }

    func textDidChange(_ notification: Notification) { positionTextEditor() }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.insertNewline(_:)), NSApp.currentEvent?.modifierFlags.contains(.shift) != true {
            return finishTextEditing(commit: true)
        }
        return false
    }

    private func positionTextEditor() {
        guard let editingText else { return }
        var mark = editingText.mark
        mark.text = editingText.view.string + " "
        if mark.textBoxWidth == nil { mark.textBoxWidth = 0.34 }
        guard let frame = textBounds(for: mark, size: bounds.size) else { return }
        editingText.view.font = textFont(for: mark, size: bounds.size)
        editingText.view.frame = frame.insetBy(dx: -2, dy: -1)
    }

    private func resize(_ mark: inout SlideMark, by delta: CGPoint) {
        switch mark.tool {
        case .line, .arrow:
            guard mark.points.count > 1 else { return }
            let end = mark.points.count - 1
            mark.points[end].x += delta.x
            mark.points[end].y += delta.y
        case .rectangle, .ellipse:
            guard let first = mark.points.first, let last = mark.points.last else { return }
            let x = min(first.x, last.x)
            let y = min(first.y, last.y)
            let w = max(0.002, abs(first.x - last.x))
            let h = max(0.002, abs(first.y - last.y))
            let sx = max(0.004, w + delta.x) / w
            let sy = max(0.004, h + delta.y) / h
            mark.points = mark.points.map { CGPoint(x: x + ($0.x - x) * sx, y: y + ($0.y - y) * sy) }
        case .text:
            guard let anchor = mark.points.first, let box = textBounds(for: mark, size: bounds.size) else { return }
            let available = max(0.04, 1 - anchor.x)
            mark.textBoxWidth = min(available, max(0.04, box.width / bounds.width + delta.x))
            let pointsPerUnit = min(bounds.width, bounds.height) / 180
            let fontDelta = delta.y * bounds.height / max(0.01, pointsPerUnit)
            mark.width = max(3, min(64, mark.width + Int(fontDelta.rounded())))
        default:
            break
        }
    }

    private func normalizedPoint(for event: NSEvent) -> CGPoint? {
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let point = convert(event.locationInWindow, from: nil)
        return CGPoint(x: max(0, min(1, point.x / bounds.width)),
                       y: max(0, min(1, point.y / bounds.height)))
    }

    private func refresh() {
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
        onChange?()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        render(in: context, size: bounds.size, includesGesture: true)
    }

    func render(in context: CGContext, size: CGSize, includesGesture: Bool = false, includesBoard: Bool = true) {
        guard inkVisible, isReady else { return }
        context.saveGState()
        let area = CGRect(origin: .zero, size: size)
        context.clip(to: area)
        let markup = history.current
        if includesBoard, markup.board != .slide {
            context.setFillColor((markup.board == .whiteboard ? NSColor.white : .black).cgColor)
            context.fill(area)
        }
        for (index, mark) in markup.marks.enumerated() {
            if includesGesture && (erased.contains(index) || editingText?.index == index ||
                                   (draft != nil && dragStart != nil && selectedIndex == index)) {
                continue
            }
            draw(mark, in: context, size: size)
        }
        if includesGesture {
            if let draft { draw(draft, in: context, size: size) }
            if isDrawing, editingText == nil, let selectedIndex, markup.marks.indices.contains(selectedIndex) {
                drawSelection(dragStart == nil ? markup.marks[selectedIndex] : draft ?? markup.marks[selectedIndex], in: context)
            }
            drawLaser(in: context, size: size)
        }
        context.restoreGState()
    }

    private func drawLaser(in context: CGContext, size: CGSize) {
        guard !laserTrail.isEmpty else { return }
        let pixels = min(size.width, size.height) / 1080
        for (index, point) in laserTrail.enumerated() {
            let opacity = CGFloat(index + 1) / CGFloat(laserTrail.count)
            let center = scale(point, to: size)
            let radius = (4 + 8 * opacity) * pixels
            context.setFillColor(NSColor.systemRed.withAlphaComponent(0.85 * opacity).cgColor)
            context.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
        }
    }

    private func draw(_ mark: SlideMark, in context: CGContext, size: CGSize) {
        if mark.tool == .text, let frame = textBounds(for: mark, size: size) {
            for outlined in [true, false] {
                NSAttributedString(string: mark.text, attributes: textStyle(for: mark, size: size, outlined: outlined))
                    .draw(with: frame, options: [.usesLineFragmentOrigin, .usesFontLeading])
            }
            return
        }
        let path = path(for: mark, size: size)
        let width = strokeWidth(for: mark, size: size)
        context.saveGState()
        context.setLineCap(.round)
        context.setLineJoin(.round)
        if mark.tool == .highlighter {
            context.setAlpha(0.42)
        } else {
            context.setStrokeColor(NSColor.black.withAlphaComponent(0.68).cgColor)
            context.setLineWidth(width * 1.5)
            context.addPath(path)
            context.strokePath()
        }
        context.setStrokeColor(mark.paint.color.cgColor)
        context.setLineWidth(width)
        context.addPath(path)
        context.strokePath()
        context.restoreGState()
    }

    private func path(for mark: SlideMark, size: CGSize) -> CGPath {
        let points = mark.points.map { scale($0, to: size) }
        let path = CGMutablePath()
        guard let start = points.first, let end = points.last else { return path }
        let rect = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                          width: abs(end.x - start.x), height: abs(end.y - start.y))
        switch mark.tool {
        case .rectangle:
            path.addRect(rect)
        case .ellipse:
            path.addEllipse(in: rect)
        case .arrow:
            path.move(to: start)
            path.addLine(to: end)
            let dx = end.x - start.x
            let dy = end.y - start.y
            let length = hypot(dx, dy)
            if length > 0 {
                let head = min(strokeWidth(for: mark, size: size) * 4, length * 0.45)
                let back = CGPoint(x: end.x - dx / length * head, y: end.y - dy / length * head)
                let wing = CGVector(dx: -dy / length * head * 0.55, dy: dx / length * head * 0.55)
                path.move(to: CGPoint(x: back.x + wing.dx, y: back.y + wing.dy))
                path.addLine(to: end)
                path.addLine(to: CGPoint(x: back.x - wing.dx, y: back.y - wing.dy))
            }
        default:
            path.addLines(between: points)
            if points.count == 1 {
                path.move(to: start)
                path.addLine(to: CGPoint(x: start.x + 0.01, y: start.y))
            }
        }
        return path
    }

    private func mark(at point: CGPoint, includeInterior: Bool = false) -> Int? {
        let marks = history.current.marks
        let size = bounds.size
        let location = scale(point, to: size)
        return marks.indices.reversed().first { index in
            guard !erased.contains(index) else { return false }
            let mark = marks[index]
            if mark.tool == .text {
                return textBounds(for: mark, size: size)?.insetBy(dx: -6, dy: -6).contains(location) == true
            }
            let shape = path(for: mark, size: size)
            if includeInterior, (mark.tool == .rectangle || mark.tool == .ellipse), shape.contains(location) { return true }
            let width = max(14, strokeWidth(for: mark, size: size) + 12)
            return shape.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1)
                .contains(location)
        }
    }

    private func selectionBounds(for mark: SlideMark) -> CGRect {
        let rect = textBounds(for: mark, size: bounds.size) ?? path(for: mark, size: bounds.size).boundingBoxOfPath
        let padding: CGFloat = mark.tool == .text ? 3 : max(3, strokeWidth(for: mark, size: bounds.size) / 2 + 2)
        return rect.insetBy(dx: -padding, dy: -padding)
    }

    private func resizeHandle(for mark: SlideMark) -> CGRect? {
        let point: CGPoint
        switch mark.tool {
        case .line, .arrow:
            guard let anchor = mark.points.last else { return nil }
            point = scale(anchor, to: bounds.size)
        case .rectangle, .ellipse, .text:
            let box = selectionBounds(for: mark)
            point = CGPoint(x: box.maxX, y: box.maxY)
        default:
            return nil
        }
        return CGRect(x: point.x - 3.5, y: point.y - 3.5, width: 7, height: 7)
    }

    private func drawSelection(_ mark: SlideMark, in context: CGContext) {
        let rect = selectionBounds(for: mark)
        guard !rect.isNull else { return }
        context.saveGState()
        context.setLineWidth(1)
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.85).cgColor)
        context.setLineDash(phase: 0, lengths: [3, 3])
        context.setShadow(offset: .zero, blur: 2, color: NSColor.black.cgColor)
        context.stroke(rect)
        if let handle = resizeHandle(for: mark) {
            context.setFillColor(NSColor.white.cgColor)
            context.fill(handle)
        }
        context.restoreGState()
    }

    private func scale(_ point: CGPoint, to size: CGSize) -> CGPoint {
        CGPoint(x: point.x * size.width, y: point.y * size.height)
    }

    private func strokeWidth(for mark: SlideMark, size: CGSize) -> CGFloat {
        let width = mark.tool == .highlighter ? max(12, mark.width * 4) : mark.width
        return CGFloat(width) * min(size.width, size.height) / 1080
    }

    private func textBounds(for mark: SlideMark, size: CGSize) -> CGRect? {
        guard mark.tool == .text, let point = mark.points.first else { return nil }
        let origin = scale(point, to: size)
        let text = NSAttributedString(string: mark.text.isEmpty ? " " : mark.text, attributes: textStyle(for: mark, size: size))
        let natural = ceil(text.size().width) + 1
        let width = max(1, min(mark.textBoxWidth.map { $0 * size.width } ?? natural, size.width - origin.x))
        let rect = text.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                     options: [.usesLineFragmentOrigin, .usesFontLeading])
        return CGRect(origin: origin, size: CGSize(width: width, height: max(1, ceil(rect.height))))
    }

    private func textFont(for mark: SlideMark, size: CGSize) -> NSFont {
        .systemFont(ofSize: max(1, CGFloat(max(18, mark.width * 6)) * min(size.width, size.height) / 1080), weight: .semibold)
    }

    private func textStyle(for mark: SlideMark, size: CGSize, outlined: Bool = false) -> [NSAttributedString.Key: Any] {
        let font = textFont(for: mark, size: size)
        if outlined {
            return [.font: font, .strokeColor: NSColor.black.withAlphaComponent(0.75), .strokeWidth: 5]
        }
        return [.font: font, .foregroundColor: mark.paint.color]
    }
}
