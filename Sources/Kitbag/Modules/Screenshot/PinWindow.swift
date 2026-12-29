import AppKit
import Carbon

/// Always-on-top screenshot you can drag around. Scroll to zoom, double-click or esc to close,
/// right-click for copy/save.
final class PinWindow: NSPanel {
    var onClose: ((PinWindow) -> Void)?
    var onSave: ((NSImage) -> Void)?
    let image: NSImage
    private var zoom: CGFloat = 1
    private let baseSize: NSSize

    init(image: NSImage, frame: NSRect) {
        self.image = image
        baseSize = frame.size
        super.init(contentRect: frame, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        level = .floating
        hasShadow = true
        isOpaque = false
        backgroundColor = .clear
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let view = PinImageView(frame: NSRect(origin: .zero, size: frame.size))
        view.image = image
        view.imageScaling = .scaleProportionallyUpOrDown
        view.autoresizingMask = [.width, .height]
        view.wantsLayer = true
        view.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.7).cgColor
        view.layer?.borderWidth = 1
        view.pin = self
        contentView = view
    }

    override var canBecomeKey: Bool { true }

    override func scrollWheel(with event: NSEvent) {
        let factor: CGFloat = event.scrollingDeltaY > 0 ? 1.05 : (event.scrollingDeltaY < 0 ? 1 / 1.05 : 1)
        zoom = min(5, max(0.15, zoom * factor))
        let top = frame.maxY
        let size = NSSize(width: baseSize.width * zoom, height: baseSize.height * zoom)
        setFrame(NSRect(x: frame.minX, y: top - size.height, width: size.width, height: size.height), display: true)
    }

    override func keyDown(with event: NSEvent) {
        if Int(event.keyCode) == kVK_Escape { close(); return }
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "c" { copyImage(); return }
        super.keyDown(with: event)
    }

    override func close() {
        super.close()
        onClose?(self)
    }

    @objc func copyImage() { ScreenCapture.copy(image); Toast.show("Copied to clipboard") }
    @objc func saveImage() { onSave?(image) }
    @objc func closePin() { close() }
}

private final class PinImageView: NSImageView {
    weak var pin: PinWindow?

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { window?.close(); return }
        window?.makeKey()
        window?.performDrag(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let pin else { return nil }
        let menu = NSMenu()
        menu.addItem(withTitle: "Copy", action: #selector(PinWindow.copyImage), keyEquivalent: "").target = pin
        menu.addItem(withTitle: "Save", action: #selector(PinWindow.saveImage), keyEquivalent: "").target = pin
        menu.addItem(.separator())
        menu.addItem(withTitle: "Close", action: #selector(PinWindow.closePin), keyEquivalent: "").target = pin
        return menu
    }
}
