import AppKit
import WebKit

@MainActor enum DocumentationCapture {
    enum CaptureError: LocalizedError {
        case missingImage(String)
        case annotationCheck(String)

        var errorDescription: String? {
            switch self {
            case .missingImage(let name): return "Could not capture \(name)."
            case .annotationCheck(let check): return "Annotation check failed for \(check)."
            }
        }
    }

    static func captureAnnotations(_ surface: PresentationSurface, in folder: URL) async throws {
        let canvas = surface.annotations
        surface.layoutSubtreeIfNeeded()
        guard let window = surface.window, let slide = canvas.slideIdentity,
              canvas.superview === surface, canvas.frame == surface.browser.frame else {
            throw CaptureError.annotationCheck("slide-window overlay placement")
        }

        func gesture(from start: CGPoint, to end: CGPoint, clicks: Int = 1) throws {
            let steps: [(NSEvent.EventType, CGPoint)] = [(.leftMouseDown, start), (.leftMouseDragged, end), (.leftMouseUp, end)]
            for (type, point) in steps {
                let location = canvas.convert(CGPoint(x: point.x * canvas.bounds.width, y: point.y * canvas.bounds.height), to: nil)
                guard let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: 0,
                                                    windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                    clickCount: clicks, pressure: 1) else {
                    throw CaptureError.annotationCheck("pointer event")
                }
                switch type {
                case .leftMouseDown: canvas.mouseDown(with: event)
                case .leftMouseDragged: canvas.mouseDragged(with: event)
                default: canvas.mouseUp(with: event)
                }
            }
        }

        let probe = CGPoint(x: canvas.frame.midX, y: canvas.frame.midY)
        guard canvas.hitTest(probe) == nil else { throw CaptureError.annotationCheck("pointer passthrough") }
        canvas.setDrawing(true)
        guard canvas.hitTest(probe) === canvas else { throw CaptureError.annotationCheck("drawing hit test") }
        canvas.setPaint(AnnotationInk.red.paint)
        canvas.tool = .line
        try gesture(from: CGPoint(x: 0.15, y: 0.2), to: CGPoint(x: 0.35, y: 0.2))
        canvas.undo()
        guard !canvas.hasMarks && canvas.canRedo else { throw CaptureError.annotationCheck("undo") }
        canvas.redo()

        let ink = try await AnnotationExport.png(from: surface.browser, canvas: canvas, size: CGSize(width: 400, height: 200),
                                                 inkOnly: true)
        guard let bitmap = NSBitmapImageRep(data: ink), let stroke = bitmap.colorAt(x: 100, y: 40)?.usingColorSpace(.sRGB),
              stroke.redComponent > 0.8, stroke.greenComponent < 0.5,
              bitmap.colorAt(x: 2, y: 2)?.alphaComponent == 0 else {
            throw CaptureError.annotationCheck("transparent ink export and coordinate alignment")
        }

        try await navigate(surface.browser, key: "ArrowRight")
        for _ in 0..<20 where canvas.slideIdentity == slide { try await Task.sleep(for: .milliseconds(50)) }
        guard canvas.slideIdentity != slide, !canvas.hasMarks else { throw CaptureError.annotationCheck("isolate per-slide marks") }
        try await navigate(surface.browser, key: "ArrowLeft")
        for _ in 0..<20 where canvas.slideIdentity != slide { try await Task.sleep(for: .milliseconds(50)) }
        guard canvas.slideIdentity == slide, canvas.hasMarks else { throw CaptureError.annotationCheck("restore prior slide marks") }

        let saved = try SlideAnnotationSession(data: canvas.session.encoded())
        canvas.clear()
        canvas.restore(saved)
        guard saved.slides == canvas.session.slides, canvas.hasMarks else { throw CaptureError.annotationCheck("session round trip") }
        canvas.tool = .select
        try gesture(from: CGPoint(x: 0.25, y: 0.2), to: CGPoint(x: 0.3, y: 0.28))
        guard let mark = canvas.session.slides[slide]?.marks.first, let point = mark.points.first,
              abs(point.x - 0.2) < 0.001 && abs(point.y - 0.28) < 0.001 else {
            throw CaptureError.annotationCheck("move annotation")
        }
        canvas.tool = .eraser
        try gesture(from: CGPoint(x: 0.25, y: 0.28), to: CGPoint(x: 0.25, y: 0.28))
        guard !canvas.hasMarks else { throw CaptureError.annotationCheck("erase annotation") }
        canvas.setBoard(.blackboard)
        canvas.undo()
        guard canvas.board == .slide else { throw CaptureError.annotationCheck("undo board change") }

        canvas.tool = .rectangle
        try gesture(from: CGPoint(x: 0.10, y: 0.24), to: CGPoint(x: 0.30, y: 0.40))
        try gesture(from: CGPoint(x: 0.16, y: 0.32), to: CGPoint(x: 0.16, y: 0.32))
        try gesture(from: CGPoint(x: 0.16, y: 0.32), to: CGPoint(x: 0.23, y: 0.32))
        guard let moved = canvas.session.slides[slide]?.marks.first?.points.first,
              abs(moved.x - 0.17) < 0.001 else { throw CaptureError.annotationCheck("click to select and move a finished shape") }
        try gesture(from: CGPoint(x: 0.37, y: 0.40), to: CGPoint(x: 0.47, y: 0.48))
        guard let resized = canvas.session.slides[slide]?.marks.first?.points.last,
              abs(resized.x - 0.47) < 0.001, abs(resized.y - 0.48) < 0.001,
              canvas.deleteSelection() else { throw CaptureError.annotationCheck("shape resize and selection deletion") }

        canvas.tool = .text
        let textAnchor = CGPoint(x: 0.15, y: 0.2)
        try gesture(from: textAnchor, to: textAnchor)
        guard canvas.isEditingText, let editor = window.firstResponder as? NSTextView else {
            throw CaptureError.annotationCheck("inline text focus")
        }
        editor.insertText("Inline annotation", replacementRange: editor.selectedRange())
        guard canvas.finishTextEditing(commit: true),
              canvas.session.slides[slide]?.marks.first?.text == "Inline annotation" else {
            throw CaptureError.annotationCheck("commit inline text")
        }
        let textInterior = CGPoint(x: 0.16, y: 0.21)
        try gesture(from: textInterior, to: textInterior, clicks: 2)
        guard canvas.isEditingText, (window.firstResponder as? NSTextView)?.string == "Inline annotation",
              canvas.finishTextEditing(commit: false) else { throw CaptureError.annotationCheck("reopen inline text") }
        canvas.clear()

        canvas.tool = .rectangle
        canvas.setPaint(AnnotationInk.cyan.paint)
        try gesture(from: CGPoint(x: 0.56, y: 0.31), to: CGPoint(x: 0.91, y: 0.71))
        canvas.tool = .arrow
        canvas.setPaint(AnnotationInk.yellow.paint)
        try gesture(from: CGPoint(x: 0.46, y: 0.76), to: CGPoint(x: 0.56, y: 0.64))
        canvas.setDrawing(false)
        let screenshot = try await AnnotationExport.png(from: surface.browser, canvas: canvas, size: Resolution.standard.size,
                                                        inkOnly: false)
        try screenshot.write(to: folder.appendingPathComponent("annotation.png"), options: .atomic)
        canvas.clear()
    }

    private static func navigate(_ browser: WKWebView, key: String) async throws {
        _ = try await browser.callAsyncJavaScript("document.body.dispatchEvent(new KeyboardEvent('keydown', {key, bubbles: true}));",
                                                  arguments: ["key": key], in: nil, contentWorld: .page)
    }

    static func captureToolbar(_ toolbar: AnnotationToolbar, canvas: SlideAnnotationCanvas, in folder: URL) throws {
        func descendants(of view: NSView) -> [NSView] {
            [view] + view.subviews.flatMap { descendants(of: $0) }
        }
        guard let window = toolbar.window, let horizontal = window.contentView else {
            throw CaptureError.missingImage("annotation toolbar")
        }
        let buttons = descendants(of: horizontal).compactMap { $0 as? NSButton }
        let swatches = buttons.filter { $0.accessibilityLabel()?.hasPrefix("Color ") == true }
        guard swatches.map(\.toolTip) == ["White", "Red", "Green", "Blue"],
              let pen = buttons.first(where: { $0.toolTip == "Pen" }),
              let red = buttons.first(where: { $0.toolTip == "Red" }),
              let cursor = buttons.first(where: { $0.toolTip == "Cursor (Escape)" }) else {
            throw CaptureError.annotationCheck("drawing tool, ink swatch, and cursor")
        }
        pen.performClick(nil)
        red.performClick(nil)
        guard canvas.isDrawing, canvas.tool == .pen, canvas.paint == AnnotationInk.red.paint, red.state == .on else {
            throw CaptureError.annotationCheck("one-click drawing and ink selection")
        }

        let paletteMenu = toolbar.makePaletteMenu()
        paletteMenu.performActionForItem(at: paletteMenu.indexOfItem(withTitle: "Purple"))
        guard canvas.paint == AnnotationInk.purple.paint, red.toolTip == "Purple", red.state == .on else {
            throw CaptureError.annotationCheck("replace the selected swatch through the palette")
        }
        paletteMenu.performActionForItem(at: paletteMenu.indexOfItem(withTitle: "Red"))
        var previousSwatchWidth: CGFloat = 0
        for scale in [CGFloat(0.8), 1, 1.4] {
            toolbar.setSize(scale)
            let bitmap = try windowBitmap(window, name: "toolbar at \(scale)")
            let boxes = swatches.map { $0.convert($0.bounds, to: horizontal) }
            guard boxes.allSatisfy({ horizontal.bounds.contains($0) }),
                  zip(boxes, boxes.dropFirst()).allSatisfy({ !$0.intersects($1) }),
                  let first = boxes.first, first.width > previousSwatchWidth else {
                throw CaptureError.annotationCheck("swatch geometry at \(scale)")
            }
            previousSwatchWidth = first.width
            let xScale = CGFloat(bitmap.pixelsWide) / horizontal.bounds.width
            let yScale = CGFloat(bitmap.pixelsHigh) / horizontal.bounds.height
            for (index, box) in boxes.enumerated() {
                let y = box.minY + box.height * 0.7
                let row = horizontal.isFlipped ? y : horizontal.bounds.maxY - y
                let x = Int((box.minX + box.width * 0.24) * xScale)
                var samples = [UInt](repeating: 0, count: bitmap.samplesPerPixel)
                bitmap.getPixel(&samples, atX: x, y: Int(row * yScale))
                let channels = samples.prefix(3).map(Double.init)
                let intensity = Double((1 << bitmap.bitsPerSample) - 1)
                let correctColor = index == 0 ? channels.allSatisfy { $0 > 0.75 * intensity } :
                    channels[index - 1] >= channels.max()! && channels[index - 1] - channels.min()! > 0.25 * intensity
                guard correctColor else {
                    try write(bitmap, named: "toolbar-failure", in: folder)
                    throw CaptureError.annotationCheck("rendered swatch colors at \(scale), pixel \(x),\(Int(row * yScale))")
                }
            }
        }
        toolbar.setSize(1)
        try captureWindow(window, named: "annotation-toolbar", in: folder)
        cursor.performClick(nil)
        guard !canvas.isDrawing, cursor.state == .on else {
            throw CaptureError.annotationCheck("cursor mode restores click-through")
        }

        toolbar.setLayout(orientation: .vertical)
        let vertical = window.frame.size
        guard vertical.height > vertical.width else { throw CaptureError.annotationCheck("vertical toolbar layout") }
        try captureWindow(window, named: "annotation-toolbar-vertical", in: folder)

        guard let root = window.contentView else { throw CaptureError.annotationCheck("toolbar content") }
        root.layoutSubtreeIfNeeded()
        let controls = descendants(of: root)
        let verticalButtons = controls.compactMap { $0 as? NSButton }
        guard let palette = verticalButtons.first(where: { $0.toolTip == "Edit selected swatch" }),
              let eraser = verticalButtons.first(where: { $0.toolTip == "Eraser" }),
              let board = verticalButtons.first(where: { $0.toolTip == "Annotation background" }),
              let stroke = verticalButtons.first(where: { $0.toolTip == "Annotation stroke width" }),
              let button = verticalButtons.first(where: { $0.toolTip == "Cursor (Escape)" }),
              let grip = controls.compactMap({ $0 as? ResizeGrip }).first else {
            throw CaptureError.annotationCheck("toolbar controls and resize grip")
        }
        func alignmentFrame(_ control: NSView) -> NSRect {
            control.superview?.convert(control.alignmentRect(forFrame: control.frame), to: root) ?? .zero
        }
        let paletteFrame = alignmentFrame(palette)
        let eraserFrame = alignmentFrame(eraser)
        let boardFrame = alignmentFrame(board)
        let strokeFrame = alignmentFrame(stroke)
        let verticalSwatchFrames = swatches.map { $0.convert($0.bounds, to: root) }
        let firstSwatch = verticalSwatchFrames[0]
        let secondRow = verticalSwatchFrames[2]
        let rowPitch = abs(firstSwatch.midY - secondRow.midY)
        guard abs(paletteFrame.midY - eraserFrame.midY) < 1, paletteFrame.minX >= eraserFrame.maxX,
              boardFrame.minX >= root.bounds.minX + 7, boardFrame.maxX <= root.bounds.maxX - 7 else {
            throw CaptureError.annotationCheck("vertical toolbar padding and row alignment: \(boardFrame), \(paletteFrame), \(eraserFrame), \(root.bounds)")
        }
        guard abs(boardFrame.minX - strokeFrame.minX) < 1, abs(boardFrame.width - strokeFrame.width) < 1,
              verticalSwatchFrames.allSatisfy({ $0.size == firstSwatch.size }),
              abs(firstSwatch.width - eraserFrame.width) < 1,
              abs(abs(secondRow.midY - strokeFrame.midY) - rowPitch) < 1,
              abs(abs(strokeFrame.midY - boardFrame.midY) - rowPitch) < 1 else {
            throw CaptureError.annotationCheck("vertical toolbar widths and row spacing")
        }
        let width = button.convert(button.bounds, to: root).width
        let start = grip.convert(NSPoint(x: 8, y: 8), to: nil)
        let events: [(NSEvent.EventType, NSPoint)] = [
            (.leftMouseDown, start), (.leftMouseDragged, NSPoint(x: start.x + 24, y: start.y - 90))
        ]
        for (type, point) in events {
            guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                                windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                clickCount: 1, pressure: 1) else {
                throw CaptureError.annotationCheck("toolbar resize gesture")
            }
            if type == .leftMouseDown { grip.mouseDown(with: event) }
            else { grip.mouseDragged(with: event) }
        }
        root.layoutSubtreeIfNeeded()
        guard window.frame.height > vertical.height, button.convert(button.bounds, to: root).width > width else {
            throw CaptureError.annotationCheck("scaling controls with the toolbar")
        }

        toolbar.setSize(1)
        toolbar.setLayout(orientation: .horizontal)
        guard window.frame.width > window.frame.height else {
            throw CaptureError.annotationCheck("return to horizontal toolbar layout")
        }

        let suite = "org.presentationmeld.documentation-palette.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { throw CaptureError.annotationCheck("palette preferences") }
        defer { defaults.removePersistentDomain(forName: suite) }
        let session = WindowSession(defaults: defaults)
        var saved = AnnotationPalette()
        if saved.select(1) { saved.replace(AnnotationInk.purple.paint, at: saved.selectedIndex) }
        session.rememberAnnotationPalette(saved)
        guard session.annotationPalette == saved else { throw CaptureError.annotationCheck("save and restore the palette") }
    }

    static func captureSlide(_ browser: WKWebView, named name: String = "getting-started", width: CGFloat = 600,
                             in folder: URL) async throws {
        let configuration = WKSnapshotConfiguration()
        configuration.snapshotWidth = NSNumber(value: Double(width))
        let image = try await browser.takeSnapshot(configuration: configuration)
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else {
            throw CaptureError.missingImage(name)
        }
        try write(bitmap, named: name, in: folder)
    }

    static func captureWindow(_ window: NSWindow?, named name: String, in folder: URL) throws {
        try write(windowBitmap(window, name: name), named: name, in: folder)
    }

    private static func windowBitmap(_ window: NSWindow?, name: String) throws -> NSBitmapImageRep {
        guard let content = window?.contentView,
              let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
            throw CaptureError.missingImage(name)
        }
        content.layoutSubtreeIfNeeded()
        content.effectiveAppearance.performAsCurrentDrawingAppearance {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            window?.backgroundColor.setFill()
            content.bounds.fill()
            content.displayIgnoringOpacity(content.bounds, in: context)
            NSGraphicsContext.restoreGraphicsState()
        }
        return bitmap
    }

    private static func write(_ bitmap: NSBitmapImageRep, named name: String, in folder: URL) throws {
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw CaptureError.missingImage(name)
        }
        try data.write(to: folder.appendingPathComponent(name + ".png"), options: .atomic)
    }
}
