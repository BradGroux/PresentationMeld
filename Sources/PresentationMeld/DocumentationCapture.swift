import AppKit
import WebKit

@MainActor enum DocumentationCapture {
    enum CaptureError: Error {
        case missingImage(String)
    }

    static func captureSlide(_ browser: WKWebView, in folder: URL) async throws {
        let configuration = WKSnapshotConfiguration()
        configuration.snapshotWidth = 600
        let image = try await browser.takeSnapshot(configuration: configuration)
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else {
            throw CaptureError.missingImage("slide")
        }
        try write(bitmap, named: "getting-started", in: folder)
    }

    static func captureWindow(_ window: NSWindow?, named name: String, in folder: URL) throws {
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
        try write(bitmap, named: name, in: folder)
    }

    private static func write(_ bitmap: NSBitmapImageRep, named name: String, in folder: URL) throws {
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw CaptureError.missingImage(name)
        }
        try data.write(to: folder.appendingPathComponent(name + ".png"), options: .atomic)
    }
}
