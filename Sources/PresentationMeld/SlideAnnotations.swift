import AppKit

enum AnnotationTool: Int, CaseIterable, Codable {
    case pen, highlighter, line, rectangle, ellipse, arrow, text, laser, select, eraser

    var title: String { String(describing: self).capitalized }
}

struct AnnotationPaint: Codable, Equatable {
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat

    init(rgb: UInt32) {
        red = CGFloat(rgb >> 16) / 255
        green = CGFloat((rgb >> 8) & 255) / 255
        blue = CGFloat(rgb & 255) / 255
    }

    init?(_ color: NSColor) {
        guard let rgb = color.usingColorSpace(.sRGB) else { return nil }
        red = max(0, min(1, rgb.redComponent))
        green = max(0, min(1, rgb.greenComponent))
        blue = max(0, min(1, rgb.blueComponent))
    }

    var color: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: 1) }
    var isValid: Bool { [red, green, blue].allSatisfy { (0...1).contains($0) } }

    var contrastColor: NSColor {
        func linear(_ channel: CGFloat) -> CGFloat {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        return luminance > 0.179 ? .black : .white
    }

    var swatch: NSImage {
        NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            color.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3).fill()
            return true
        }
    }
}

enum AnnotationInk: Int, CaseIterable {
    case yellow, red, orange, cyan, blue, green, purple, pink, white, black

    var title: String { String(describing: self).capitalized }

    var paint: AnnotationPaint {
        let rgb: UInt32
        switch self {
        case .yellow: rgb = 0xFFD84A
        case .red: rgb = 0xFF514D
        case .orange: rgb = 0xFF9B42
        case .cyan: rgb = 0x3CE1F4
        case .blue: rgb = 0x679BFF
        case .green: rgb = 0x55E58B
        case .purple: rgb = 0xBE8CFF
        case .pink: rgb = 0xFF78C9
        case .white: rgb = 0xFFFFFF
        case .black: rgb = 0x13151A
        }
        return AnnotationPaint(rgb: rgb)
    }

    var swatch: NSImage { paint.swatch }
}

struct AnnotationPalette: Codable, Equatable {
    static let defaultColors = [AnnotationInk.white, .red, .green, .blue].map(\.paint)

    private(set) var colors = Self.defaultColors
    private(set) var selectedIndex = 0

    var isValid: Bool {
        colors.count == Self.defaultColors.count && colors.indices.contains(selectedIndex) && colors.allSatisfy(\.isValid)
    }

    var selectedColor: AnnotationPaint { colors[selectedIndex] }

    mutating func select(_ index: Int) -> Bool {
        guard colors.indices.contains(index) else { return false }
        selectedIndex = index
        return true
    }

    mutating func replace(_ color: AnnotationPaint, at index: Int) {
        guard colors.indices.contains(index) else { return }
        colors[index] = color
    }
}

enum AnnotationBoard: Int, CaseIterable, Codable {
    case slide, whiteboard, blackboard

    var title: String { String(describing: self).capitalized }
}

enum AnnotationCommand {
    case toggle, cursor, hide, undo, redo, clear, customColor
    case tool(AnnotationTool), swatch(Int), ink(AnnotationInk), width(Int), board(AnnotationBoard)
}

struct SlideMark: Codable, Equatable {
    let tool: AnnotationTool
    var paint: AnnotationPaint
    var width: Int
    var points: [CGPoint]
    var text = ""
    var textBoxWidth: CGFloat? = nil
}

struct SlideMarkup: Codable, Equatable {
    var board: AnnotationBoard = .slide
    var marks: [SlideMark] = []
}

struct SlideAnnotationSession: Codable {
    var version = 1
    var slides: [String: SlideMarkup]

    init(slides: [String: SlideMarkup]) { self.slides = slides }

    init(data: Data) throws {
        self = try JSONDecoder().decode(Self.self, from: data)
        guard version == 1 else {
            throw CocoaError(.fileReadUnknown, userInfo: [NSLocalizedDescriptionKey: "This annotation session version is unsupported."])
        }
        for markup in slides.values {
            for mark in markup.marks {
                guard (1...64).contains(mark.width), !mark.points.isEmpty,
                      mark.points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
                      mark.textBoxWidth.map({ (0...1).contains($0) && $0 > 0 }) ?? true,
                      mark.paint.isValid else {
                    throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: "The annotation session contains an invalid mark."])
                }
            }
        }
    }

    func encoded() throws -> Data { try JSONEncoder().encode(self) }
}

struct AnnotationHistory {
    private var past: [SlideMarkup] = []
    private var future: [SlideMarkup] = []
    var current = SlideMarkup()

    init(current: SlideMarkup = SlideMarkup()) { self.current = current }

    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }

    mutating func record(before: SlideMarkup) {
        guard before != current else { return }
        past.append(before)
        if past.count > 64 { past.removeFirst() }
        future.removeAll()
    }

    mutating func undo() {
        guard let previous = past.popLast() else { return }
        future.append(current)
        current = previous
    }

    mutating func redo() {
        guard let next = future.popLast() else { return }
        past.append(current)
        current = next
    }
}
