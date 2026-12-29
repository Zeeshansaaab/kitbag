import AppKit
import SwiftUI

final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// One capture: frozen screen overlay + toolbar. Lives until copy/save/pin/cancel.
@MainActor
final class CaptureSession {
    private let screen: NSScreen
    private let mode: CaptureMode
    private let state = EditorState()
    private let window: OverlayWindow
    private let view: CaptureOverlayView
    private var toolbar: NSHostingView<CaptureToolbar>?
    private weak var controller: ScreenshotController?
    private let previousApp: NSRunningApplication?

    init(screen: NSScreen, image: CGImage, mode: CaptureMode, previousApp: NSRunningApplication?,
         controller: ScreenshotController) {
        self.screen = screen
        self.mode = mode
        self.previousApp = previousApp
        self.controller = controller

        view = CaptureOverlayView(frame: CGRect(origin: .zero, size: screen.frame.size), image: image, mode: mode, state: state)
        window = OverlayWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.setFrame(screen.frame, display: false)
        window.level = .screenSaver
        window.isOpaque = true
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.acceptsMouseMovedEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.contentView = view

        let bar = NSHostingView(rootView: CaptureToolbar(state: state) { [weak self] in self?.handle($0) })
        bar.isHidden = true
        view.addSubview(bar)
        toolbar = bar

        view.onCommand = { [weak self] in self?.handle($0) }
        view.onToolbarVisibility = { [weak self] in self?.layoutToolbar(visible: $0) }
        view.onSelectionFinished = { [weak self] in self?.finishSelection($0) }
    }

    func start() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        if mode == .annotateFull { view.selectAll() }
    }

    private func layoutToolbar(visible: Bool) {
        guard let toolbar, let sel = view.selection else { return }
        toolbar.isHidden = !visible
        guard visible else { return }
        let size = toolbar.fittingSize
        let b = view.bounds
        var y = sel.minY - size.height - 10
        if y < 8 { y = sel.maxY + 10 }                                    // no room below → above
        if y + size.height > b.height - 8 { y = max(8, sel.minY + 10) }   // no room above → inside
        let x = min(max(8, sel.midX - size.width / 2), max(8, b.width - size.width - 8))
        toolbar.frame = CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    private func handle(_ command: ToolbarCommand) {
        switch command {
        case .undo:
            view.undo()
            window.makeFirstResponder(view)
        case .redo:
            view.redo()
            window.makeFirstResponder(view)
        case .cancel:
            close()
        case .copy:
            guard let image = view.renderSelection() else { return }
            close()
            controller?.copy(image)
        case .save:
            guard let image = view.renderSelection() else { return }
            close()
            controller?.save(image)
        case .saveAs:
            guard let image = view.renderSelection() else { return }
            close(restoreFocus: false)
            controller?.saveAs(image)
        case .pin:
            guard let image = view.renderSelection(), let sel = view.selection else { return }
            close()
            controller?.pin(image, frame: sel.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY))
        case .ocr:
            guard let cg = view.croppedCGImage() else { return }
            close()
            controller?.recognize(cg)
        }
    }

    private func finishSelection(_ rect: CGRect) {
        switch mode {
        case .ocr:
            let cg = view.croppedCGImage(rect)
            close()
            if let cg { controller?.recognize(cg) }
        case .record:
            close()
            controller?.startRecording(rect: rect, on: screen)
        default:
            break
        }
    }

    private func close(restoreFocus: Bool = true) {
        window.orderOut(nil)
        if restoreFocus { previousApp?.activate() }
        controller?.sessionEnded()
    }
}
