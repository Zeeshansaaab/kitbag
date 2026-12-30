import AppKit
import Carbon
import CoreImage

enum CaptureMode { case annotate, annotateFull, ocr, record }

enum ToolbarCommand { case copy, save, saveAs, pin, ocr, undo, redo, cancel }

@MainActor
final class EditorState: ObservableObject {
    @Published var tool: Tool = .rectangle
    @Published var color: NSColor = .systemRed
    @Published var width: CGFloat = 4
    @Published var canUndo = false
    @Published var canRedo = false
}

/// Full-screen frozen screenshot: drag to select, then draw annotations inside the selection.
@MainActor
final class CaptureOverlayView: NSView {
    enum Phase { case selecting, editing }

    private enum Drag {
        case none
        case newSelection(origin: CGPoint, previous: CGRect?)
        case move(start: CGPoint, original: CGRect)
        case resize(handle: Int, original: CGRect)
        case drawing
    }

    let baseImage: NSImage
    let baseCG: CGImage
    let scale: CGFloat
    let mode: CaptureMode
    let state: EditorState

    private(set) var phase: Phase = .selecting
    private(set) var selection: CGRect?
    private var annotations: [Annotation] = []
    private var redoStack: [Annotation] = []
    private var current: Annotation?
    private var drag: Drag = .none
    private var textField: NSTextField?
    private var scrollAccumulator: CGFloat = 0
    private lazy var pixelatedImage: NSImage? = makePixelated()

    var onSelectionFinished: ((CGRect) -> Void)?
    var onCommand: ((ToolbarCommand) -> Void)?
    var onToolbarVisibility: ((Bool) -> Void)?

    init(frame: CGRect, image: CGImage, mode: CaptureMode, state: EditorState) {
        baseCG = image
        baseImage = NSImage(cgImage: image, size: frame.size)
        scale = CGFloat(image.width) / max(frame.width, 1)
        self.mode = mode
        self.state = state
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    func selectAll() {
        if mode == .ocr || mode == .record {
            onSelectionFinished?(bounds)
            return
        }
        selection = bounds
        phase = .editing
        needsDisplay = true
        onToolbarVisibility?(true)
    }

    // MARK: - Undo

    func undo() {
        commitText()
        guard let last = annotations.popLast() else { return }
        redoStack.append(last)
        syncUndo()
    }

    func redo() {
        guard let a = redoStack.popLast() else { return }
        annotations.append(a)
        syncUndo()
    }

    private func push(_ a: Annotation) {
        annotations.append(a)
        redoStack.removeAll()
        syncUndo()
    }

    private func syncUndo() {
        state.canUndo = !annotations.isEmpty
        state.canRedo = !redoStack.isEmpty
        needsDisplay = true
    }

    // MARK: - Selection handles

    private func handlePoints(_ r: CGRect) -> [CGPoint] {
        [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
         CGPoint(x: r.maxX, y: r.midY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.midX, y: r.maxY),
         CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.midY)]
    }

    /// Which edges each handle moves: (left, right, bottom, top).
    private static let handleEdges: [(Bool, Bool, Bool, Bool)] = [
        (true, false, true, false), (false, false, true, false), (false, true, true, false), (false, true, false, false),
        (false, true, false, true), (false, false, false, true), (true, false, false, true), (true, false, false, false),
    ]

    private func hitHandle(_ p: CGPoint) -> Int? {
        guard phase == .editing, let sel = selection, sel != bounds else { return nil }
        return handlePoints(sel).firstIndex { hypot($0.x - p.x, $0.y - p.y) < 9 }
    }

    private func clamp(_ p: CGPoint) -> CGPoint {
        CGPoint(x: min(max(p.x, 0), bounds.width), y: min(max(p.y, 0), bounds.height))
    }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        let p = clamp(convert(event.locationInWindow, from: nil))
        commitText()

        if phase == .selecting {
            drag = .newSelection(origin: p, previous: nil)
            selection = CGRect(origin: p, size: .zero)
            needsDisplay = true
            return
        }
        guard let sel = selection else { return }

        if let h = hitHandle(p) {
            drag = .resize(handle: h, original: sel)
            onToolbarVisibility?(false)
            return
        }

        switch state.tool {
        case .select:
            if sel.contains(p) {
                drag = .move(start: p, original: sel)
            } else {
                drag = .newSelection(origin: p, previous: sel)
                selection = CGRect(origin: p, size: .zero)
            }
            onToolbarVisibility?(false)
        case .text:
            beginText(at: p)
        case .counter:
            let next = (annotations.filter { $0.tool == .counter }.map(\.number).max() ?? 0) + 1
            push(Annotation(tool: .counter, color: state.color, width: state.width, start: p, end: p, number: next))
        default:
            current = Annotation(tool: state.tool, color: state.color, width: state.width, start: p, end: p, points: [p])
            drag = .drawing
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let p = clamp(convert(event.locationInWindow, from: nil))
        switch drag {
        case .newSelection(let o, _):
            selection = CGRect(x: min(o.x, p.x), y: min(o.y, p.y), width: abs(p.x - o.x), height: abs(p.y - o.y))
        case .move(let start, let original):
            var r = original.offsetBy(dx: p.x - start.x, dy: p.y - start.y)
            r.origin.x = min(max(0, r.origin.x), bounds.width - r.width)
            r.origin.y = min(max(0, r.origin.y), bounds.height - r.height)
            selection = r
        case .resize(let handle, let o):
            let e = Self.handleEdges[handle]
            var minX = o.minX, maxX = o.maxX, minY = o.minY, maxY = o.maxY
            if e.0 { minX = p.x }
            if e.1 { maxX = p.x }
            if e.2 { minY = p.y }
            if e.3 { maxY = p.y }
            selection = CGRect(x: min(minX, maxX), y: min(minY, maxY), width: abs(maxX - minX), height: abs(maxY - minY))
        case .drawing:
            current?.end = p
            current?.points.append(p)
        case .none:
            break
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        switch drag {
        case .newSelection(_, let previous):
            if let s = selection, s.width >= 4, s.height >= 4 {
                if phase == .selecting && (mode == .ocr || mode == .record) {
                    drag = .none
                    onSelectionFinished?(s)
                    return
                }
                phase = .editing
            } else {
                selection = previous // a click (no drag) keeps whatever was there
            }
        case .resize:
            if let s = selection, s.width < 4 || s.height < 4 { selection = s.insetBy(dx: -2, dy: -2) }
        case .drawing:
            if let a = current, a.isMeaningful { push(a) }
            current = nil
        default:
            break
        }
        drag = .none
        if phase == .editing, selection != nil { onToolbarVisibility?(true) }
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        guard phase == .editing else { return }
        scrollAccumulator += event.scrollingDeltaY
        let threshold: CGFloat = event.hasPreciseScrollingDeltas ? 8 : 1
        if abs(scrollAccumulator) >= threshold {
            state.width = min(30, max(1, state.width + (scrollAccumulator > 0 ? 1 : -1)))
            scrollAccumulator = 0
        }
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        let cmd = event.modifierFlags.contains(.command)
        let shift = event.modifierFlags.contains(.shift)
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        switch Int(event.keyCode) {
        case kVK_Escape:
            onCommand?(.cancel)
            return
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if phase == .selecting { selectAll() } else { onCommand?(.copy) }
            return
        case kVK_Delete, kVK_ForwardDelete:
            if phase == .editing { undo() }
            return
        case kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow:
            nudge(Int(event.keyCode), by: shift ? 10 : 1)
            return
        default:
            break
        }

        guard phase == .editing else { return }
        if cmd {
            switch chars {
            case "c": onCommand?(.copy)
            case "s": onCommand?(shift ? .saveAs : .save)
            case "z": shift ? redo() : undo()
            case "p": onCommand?(.pin)
            case "t": onCommand?(.ocr)
            default: super.keyDown(with: event)
            }
            return
        }
        if let tool = Tool.allCases.first(where: { $0.key == chars }) { state.tool = tool }
    }

    override func cancelOperation(_ sender: Any?) {
        if textField != nil {
            commitText()
            window?.makeFirstResponder(self)
        } else {
            onCommand?(.cancel)
        }
    }

    private func nudge(_ keyCode: Int, by d: CGFloat) {
        guard var s = selection, phase == .editing else { return }
        switch keyCode {
        case kVK_LeftArrow: s.origin.x -= d
        case kVK_RightArrow: s.origin.x += d
        case kVK_UpArrow: s.origin.y += d
        default: s.origin.y -= d
        }
        s.origin.x = min(max(0, s.origin.x), bounds.width - s.width)
        s.origin.y = min(max(0, s.origin.y), bounds.height - s.height)
        selection = s
        onToolbarVisibility?(true)
        needsDisplay = true
    }

    // MARK: - Text tool

    private func beginText(at p: CGPoint) {
        let size = AnnotationRenderer.fontSize(for: state.width)
        let height = ceil(size * 1.45)
        let field = NSTextField(frame: CGRect(x: p.x, y: p.y - height / 2, width: max(200, bounds.width - p.x - 10), height: height))
        field.font = .systemFont(ofSize: size, weight: .semibold)
        field.textColor = state.color
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.placeholderString = "Type, then ↩"
        field.target = self
        field.action = #selector(textFieldCommitted)
        addSubview(field)
        window?.makeFirstResponder(field)
        textField = field
    }

    @objc private func textFieldCommitted() {
        commitText()
        window?.makeFirstResponder(self)
    }

    func commitText() {
        guard let field = textField else { return }
        textField = nil
        let text = field.stringValue
        let font = field.font ?? .systemFont(ofSize: 14)
        let color = field.textColor ?? state.color
        field.removeFromSuperview()
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }

        let lineHeight = NSAttributedString(string: text, attributes: [.font: font]).size().height
        let width = (font.pointSize - 12) / 2 // inverse of AnnotationRenderer.fontSize
        var a = Annotation(tool: .text, color: color, width: width,
                           start: CGPoint(x: field.frame.minX + 2, y: field.frame.minY + (field.frame.height - lineHeight) / 2),
                           end: .zero)
        a.text = text
        push(a)
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.imageInterpolation = .high
        baseImage.draw(in: bounds)

        if let sel = selection, phase == .editing {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: sel).addClip()
            drawAnnotations(includeCurrent: true)
            NSGraphicsContext.restoreGraphicsState()
        }

        let dim = NSBezierPath(rect: bounds)
        if let sel = selection, sel.width > 0 {
            dim.append(NSBezierPath(rect: sel))
            dim.windingRule = .evenOdd
        }
        NSColor.black.withAlphaComponent(0.42).setFill()
        dim.fill()

        if let sel = selection, sel.width > 0, sel.height > 0 {
            NSColor.controlAccentColor.setStroke()
            let border = NSBezierPath(rect: sel.insetBy(dx: -0.5, dy: -0.5))
            border.lineWidth = 1.5
            border.stroke()
            drawSizeLabel(sel)
            if phase == .editing, sel != bounds {
                for p in handlePoints(sel) {
                    let r = CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)
                    NSColor.white.setFill()
                    NSBezierPath(ovalIn: r).fill()
                    NSColor.controlAccentColor.setStroke()
                    NSBezierPath(ovalIn: r).stroke()
                }
            }
        } else if phase == .selecting {
            drawHint()
        }
    }

    private func drawAnnotations(includeCurrent: Bool) {
        let all = includeCurrent ? annotations + (current.map { [$0] } ?? []) : annotations
        let needsPixels = all.contains { $0.tool == .pixelate }
        let pixels = needsPixels ? pixelatedImage : nil
        for a in all { AnnotationRenderer.draw(a, pixelated: pixels, canvas: bounds) }
    }

    private func drawSizeLabel(_ sel: CGRect) {
        let text = "\(Int((sel.width * scale).rounded())) × \(Int((sel.height * scale).rounded()))"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white,
        ]
        let s = NSAttributedString(string: text, attributes: attrs)
        let size = s.size()
        var origin = CGPoint(x: sel.minX, y: sel.maxY + 6)
        if origin.y + size.height + 4 > bounds.height { origin.y = sel.maxY - size.height - 10; origin.x += 6 }
        let bg = CGRect(x: origin.x, y: origin.y, width: size.width + 10, height: size.height + 4)
        NSColor.black.withAlphaComponent(0.7).setFill()
        NSBezierPath(roundedRect: bg, xRadius: 4, yRadius: 4).fill()
        s.draw(at: CGPoint(x: origin.x + 5, y: origin.y + 2))
    }

    private func drawHint() {
        let text: String = switch mode {
        case .ocr: "Drag over the text to copy  ·  ↩ whole screen  ·  esc cancel"
        case .record: "Drag the area to record  ·  ↩ whole screen  ·  esc cancel"
        default: "Drag to select an area  ·  ↩ whole screen  ·  esc cancel"
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 15, weight: .medium),
                                                    .foregroundColor: NSColor.white]
        let s = NSAttributedString(string: text, attributes: attrs)
        let size = s.size()
        let bg = CGRect(x: bounds.midX - size.width / 2 - 16, y: bounds.midY - size.height / 2 - 10,
                        width: size.width + 32, height: size.height + 20)
        NSColor.black.withAlphaComponent(0.6).setFill()
        NSBezierPath(roundedRect: bg, xRadius: 10, yRadius: 10).fill()
        s.draw(at: CGPoint(x: bg.minX + 16, y: bg.minY + 10))
    }

    private func makePixelated() -> NSImage? {
        let input = CIImage(cgImage: baseCG)
        guard let filter = CIFilter(name: "CIPixellate") else { return nil }
        filter.setValue(input.clampedToExtent(), forKey: kCIInputImageKey)
        filter.setValue(max(8, 12 * scale), forKey: kCIInputScaleKey)
        filter.setValue(CIVector(x: 0, y: 0), forKey: kCIInputCenterKey)
        guard let output = filter.outputImage?.cropped(to: input.extent),
              let cg = CIContext().createCGImage(output, from: input.extent) else { return nil }
        return NSImage(cgImage: cg, size: bounds.size)
    }

    // MARK: - Export

    /// Selection + annotations at full pixel resolution.
    func renderSelection() -> NSImage? {
        commitText()
        guard let sel = selection?.intersection(bounds), sel.width >= 1, sel.height >= 1 else { return nil }
        let pw = Int((sel.width * scale).rounded()), ph = Int((sel.height * scale).rounded())
        // Draw into an explicit pixel-sized CGContext and map view points → pixels ourselves.
        // (NSGraphicsContext(bitmapImageRep:) works in pixel units, so without the scale the
        // export on Retina covered ~2× the selected area.)
        let colorSpace = baseCG.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let cg = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        cg.interpolationQuality = .high
        cg.scaleBy(x: CGFloat(pw) / sel.width, y: CGFloat(ph) / sel.height)
        cg.translateBy(x: -sel.minX, y: -sel.minY)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: false)
        baseImage.draw(in: bounds)
        drawAnnotations(includeCurrent: false)
        NSGraphicsContext.restoreGraphicsState()

        guard let out = cg.makeImage() else { return nil }
        let rep = NSBitmapImageRep(cgImage: out)
        rep.size = sel.size
        let image = NSImage(size: sel.size)
        image.addRepresentation(rep)
        return image
    }

    /// Raw (un-annotated) pixels of a rect, for OCR.
    func croppedCGImage(_ rect: CGRect? = nil) -> CGImage? {
        guard let r = rect ?? selection else { return nil }
        let pixels = CGRect(x: r.minX * scale, y: (bounds.height - r.maxY) * scale,
                            width: r.width * scale, height: r.height * scale).integral
        return baseCG.cropping(to: pixels)
    }
}
