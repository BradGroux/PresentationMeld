import AppKit
import WebKit

@MainActor enum AnnotationExport {
    static func png(from browser: WKWebView, canvas: SlideAnnotationCanvas, size: CGSize, inkOnly: Bool) async throws -> Data {
        let slide = canvas.slideIdentity
        let background: NSImage?
        if inkOnly {
            background = nil
        } else {
            let configuration = WKSnapshotConfiguration()
            configuration.snapshotWidth = NSNumber(value: Double(size.width))
            background = try await browser.takeSnapshot(configuration: configuration)
        }
        guard canvas.slideIdentity == slide else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "The slide changed during export. Try again on the current slide."])
        }
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width),
                                           pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4,
                                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                           bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap)?.cgContext else {
            throw CocoaError(.fileWriteUnknown)
        }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        let area = CGRect(origin: .zero, size: size)
        context.clear(area)
        background?.draw(in: area, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
        canvas.render(in: context, size: size, includesBoard: !inkOnly)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        return data
    }
}
