import AppKit

enum Tool: String, CaseIterable, Identifiable {
    case select, rectangle, ellipse, arrow, line, pen, marker, text, counter, pixelate

    var id: String { rawValue }

    var title: String {
        switch self {
        case .select: "Select / move"
        case .rectangle: "Rectangle"
        case .ellipse: "Circle"
        case .arrow: "Arrow"
        case .line: "Line"
        case .pen: "Pen"
        case .marker: "Marker"
        case .text: "Text"
        case .counter: "Numbered marker"
        case .pixelate: "Pixelate (hide info)"
        }
    }

    var symbol: String {
        switch self {
        case .select: "cursorarrow"
        case .rectangle: "rectangle"
        case .ellipse: "circle"
        case .arrow: "arrow.up.right"
        case .line: "line.diagonal"
        case .pen: "pencil.tip"
        case .marker: "highlighter"
        case .text: "textformat"
        case .counter: "1.circle"
        case .pixelate: "squareshape.split.3x3"
        }
    }

    /// Single-letter key in the editor (Flameshot-style).
    var key: String {
        switch self {
        case .select: "v"
        case .rectangle: "r"
        case .ellipse: "c"
        case .arrow: "a"
        case .line: "l"
        case .pen: "p"
        case .marker: "m"
        case .text: "t"
        case .counter: "n"
        case .pixelate: "b"
        }
    }
}

struct Annotation {
    var tool: Tool
    var color: NSColor
    var width: CGFloat
    var start: CGPoint
    var end: CGPoint
    var points: [CGPoint] = []
    var text = ""
    var number = 0

    var rect: CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
    }

    var isMeaningful: Bool {
        switch tool {
        case .pen, .marker: points.count > 1
        case .text: !text.isEmpty
        case .counter: true
        default: hypot(end.x - start.x, end.y - start.y) > 3
        }
    }
}

enum AnnotationRenderer {
    static func fontSize(for width: CGFloat) -> CGFloat { 12 + width * 2 }

    static func draw(_ a: Annotation, pixelated: NSImage?, canvas: CGRect) {
        a.color.setStroke()
        a.color.setFill()

        switch a.tool {
        case .select:
            break

        case .rectangle:
            stroke(NSBezierPath(rect: a.rect), width: a.width)

        case .ellipse:
            stroke(NSBezierPath(ovalIn: a.rect), width: a.width)

        case .line:
            let p = NSBezierPath()
            p.move(to: a.start)
            p.line(to: a.end)
            stroke(p, width: a.width)

        case .arrow:
            drawArrow(from: a.start, to: a.end, width: a.width)

        case .pen:
            stroke(freehand(a.points), width: a.width)

        case .marker:
            a.color.withAlphaComponent(0.35).setStroke()
            let p = freehand(a.points)
            p.lineCapStyle = .square
            p.lineWidth = max(10, a.width * 4)
            p.lineJoinStyle = .round
            p.stroke()

        case .text:
            let font = NSFont.systemFont(ofSize: fontSize(for: a.width), weight: .semibold)
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
            shadow.shadowBlurRadius = 2
            shadow.shadowOffset = NSSize(width: 0, height: -1)
            let s = NSAttributedString(string: a.text, attributes: [.font: font, .foregroundColor: a.color, .shadow: shadow])
            s.draw(in: CGRect(origin: a.start, size: s.size()))

        case .counter:
            let radius = 11 + a.width
            NSBezierPath(ovalIn: CGRect(x: a.start.x - radius, y: a.start.y - radius, width: radius * 2, height: radius * 2)).fill()
            let isLight = (a.color.usingColorSpace(.deviceRGB)?.brightnessComponent ?? 0) > 0.85
            let font = NSFont.systemFont(ofSize: radius * 1.1, weight: .bold)
            let s = NSAttributedString(string: "\(a.number)", attributes: [.font: font, .foregroundColor: isLight ? NSColor.black : .white])
            let size = s.size()
            s.draw(at: CGPoint(x: a.start.x - size.width / 2, y: a.start.y - size.height / 2))

        case .pixelate:
            guard let pixelated else { return }
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: a.rect).addClip()
            pixelated.draw(in: canvas)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    private static func stroke(_ path: NSBezierPath, width: CGFloat) {
        path.lineWidth = width
        path.lineJoinStyle = .round
        path.lineCapStyle = .round
        path.stroke()
    }

    private static func freehand(_ points: [CGPoint]) -> NSBezierPath {
        let p = NSBezierPath()
        guard let first = points.first else { return p }
        p.move(to: first)
        for pt in points.dropFirst() { p.line(to: pt) }
        return p
    }

    private static func drawArrow(from s: CGPoint, to e: CGPoint, width: CGFloat) {
        let angle = atan2(e.y - s.y, e.x - s.x)
        let head = max(12, width * 4)
        let spread: CGFloat = 0.45
        let base = CGPoint(x: e.x - cos(angle) * head * 0.8, y: e.y - sin(angle) * head * 0.8)

        let shaft = NSBezierPath()
        shaft.move(to: s)
        shaft.line(to: base)
        stroke(shaft, width: width)

        let tip = NSBezierPath()
        tip.move(to: e)
        tip.line(to: CGPoint(x: e.x - cos(angle - spread) * head, y: e.y - sin(angle - spread) * head))
        tip.line(to: CGPoint(x: e.x - cos(angle + spread) * head, y: e.y - sin(angle + spread) * head))
        tip.close()
        tip.fill()
    }
}
