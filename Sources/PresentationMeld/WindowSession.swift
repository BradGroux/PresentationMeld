import AppKit

struct WindowSession {
    enum Kind: String {
        case slides, notes, playlist, cameraCue, presenter
    }

    private struct Placement: Codable {
        let display: String
        let frame: NSRect
    }

    let defaults: UserDefaults

    var presenterWasShown: Bool {
        defaults.object(forKey: visibilityKey(.presenter)) as? Bool ?? (wasShown(.notes) || wasShown(.cameraCue))
    }

    var presenterWasExpanded: Bool {
        defaults.object(forKey: "session.presenter.expanded") as? Bool ?? (wasShown(.notes) || !wasShown(.cameraCue))
    }

    var presenterExpandedHeight: CGFloat {
        let saved = defaults.double(forKey: "session.presenter.expandedHeight")
        return saved > 0 ? CGFloat(saved) : placement(for: .notes)?.frame.height ?? 340
    }

    func rememberPresenterMode(expanded: Bool, expandedHeight: CGFloat) {
        defaults.set(expanded, forKey: "session.presenter.expanded")
        defaults.set(Double(expandedHeight), forKey: "session.presenter.expandedHeight")
    }

    func restorePresenterFrame(of window: NSWindow) -> Bool {
        if restoreFrame(of: window, kind: .presenter) { return true }
        guard defaults.object(forKey: frameKey(.presenter)) == nil,
              !defaults.bool(forKey: "session.presenter.resetPlacement") else { return false }
        return restoreFrame(of: window, kind: presenterWasExpanded ? .notes : .cameraCue)
    }

    func clearPresenterFrame() {
        defaults.removeObject(forKey: frameKey(.presenter))
        defaults.set(true, forKey: "session.presenter.resetPlacement")
    }

    func rememberFrame(of window: NSWindow, kind: Kind) {
        guard let screen = window.screen else { return }
        let visible = screen.visibleFrame
        let relative = window.frame.offsetBy(dx: -visible.minX, dy: -visible.minY)
        let placement = Placement(display: screen.presentationDisplayID, frame: relative)
        if let data = try? JSONEncoder().encode(placement) {
            defaults.set(data, forKey: frameKey(kind))
        }
    }

    func restoreFrame(of window: NSWindow, kind: Kind) -> Bool {
        guard let saved = placement(for: kind),
              let screen = NSScreen.presentationDisplay(for: saved.display) else { return false }

        let visible = screen.visibleFrame
        var frame = saved.frame.offsetBy(dx: visible.minX, dy: visible.minY)
        if kind == .slides, frame.width > visible.width || frame.height > visible.height {
            let content = window.contentRect(forFrameRect: frame)
            let available = window.contentRect(forFrameRect: visible)
            let scale = min(available.width / content.width, available.height / content.height)
            let resized = NSRect(origin: content.origin,
                                 size: NSSize(width: content.width * scale, height: content.height * scale))
            frame = window.frameRect(forContentRect: resized)
        }
        frame.size.width = min(frame.width, visible.width)
        frame.size.height = min(frame.height, visible.height)
        frame.origin.x = max(visible.minX, min(frame.minX, visible.maxX - frame.width))
        frame.origin.y = max(visible.minY, min(frame.minY, visible.maxY - frame.height))
        window.setFrame(frame, display: true)
        return true
    }

    func wasShown(_ kind: Kind) -> Bool { defaults.bool(forKey: visibilityKey(kind)) }

    func setShown(_ shown: Bool, kind: Kind) { defaults.set(shown, forKey: visibilityKey(kind)) }

    private func placement(for kind: Kind) -> Placement? {
        guard let data = defaults.data(forKey: frameKey(kind)) else { return nil }
        return try? JSONDecoder().decode(Placement.self, from: data)
    }

    private func frameKey(_ kind: Kind) -> String { "session.\(kind.rawValue).frame" }

    private func visibilityKey(_ kind: Kind) -> String { "session.\(kind.rawValue).shown" }
}
