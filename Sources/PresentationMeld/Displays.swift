import AppKit
import CoreGraphics

extension NSScreen {
    private var displayNumber: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    var isBuiltInDisplay: Bool { displayNumber.map { CGDisplayIsBuiltin($0) != 0 } ?? false }

    var presentationDisplayID: String {
        guard let displayNumber, let uuid = CGDisplayCreateUUIDFromDisplayID(displayNumber)?.takeRetainedValue() else {
            return localizedName
        }
        return CFUUIDCreateString(nil, uuid) as String
    }

    static func presentationDisplay(for id: String) -> NSScreen? {
        guard !id.isEmpty else { return nil }
        return screens.first { $0.presentationDisplayID == id }
    }
}

extension NSWindow {
    func place(on display: NSScreen?) {
        guard let display, screen?.presentationDisplayID != display.presentationDisplayID else { return }
        let visible = display.visibleFrame
        let size = NSSize(width: min(frame.width, visible.width), height: min(frame.height, visible.height))
        setFrame(NSRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2,
                        width: size.width, height: size.height), display: true)
    }
}
