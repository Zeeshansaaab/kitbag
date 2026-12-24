import AppKit
import UniformTypeIdentifiers

/// Entry point for capture / OCR / pin / record actions.
@MainActor
final class ScreenshotController {
    var onStatusChange: (() -> Void)?

    private let settings = AppSettings.shared
    private var session: CaptureSession?
    private var starting = false
    private var pins: [PinWindow] = []
    private(set) var lastImage: NSImage?
    private var recorderBox: AnyObject? // ScreenRecorder (macOS 15+)

    // MARK: - Actions

    func captureArea(fromMenu: Bool = false) { begin(.annotate, fromMenu: fromMenu) }
    func captureFullScreen(fromMenu: Bool = false) { begin(.annotateFull, fromMenu: fromMenu) }
    func captureText(fromMenu: Bool = false) { begin(.ocr, fromMenu: fromMenu) }

    func toggleRecording(fromMenu: Bool = false) {
        guard #available(macOS 15.0, *) else {
            Toast.show("Screen recording needs macOS 15 or later", symbol: "xmark.octagon.fill")
            return
        }
        if let recorder = recorderBox as? ScreenRecorder, recorder.isRecording {
            Task { await recorder.stop() }
        } else {
            begin(.record, fromMenu: fromMenu)
        }
    }

    var isRecording: Bool {
        if #available(macOS 15.0, *) { return (recorderBox as? ScreenRecorder)?.isRecording ?? false }
        return false
    }

    var recordingText: String? {
        if #available(macOS 15.0, *) { return (recorderBox as? ScreenRecorder)?.elapsedText }
        return nil
    }

    func pinLast() {
        guard let lastImage else {
            Toast.show("Nothing captured yet", symbol: "photo")
            return
        }
        pin(lastImage, frame: nil)
    }

    func openFolder() { NSWorkspace.shared.open(settings.saveFolder) }

    // MARK: - Session

    private func begin(_ mode: CaptureMode, fromMenu: Bool) {
        guard session == nil, !starting else { return }
        guard Permissions.screenRecording else {
            Permissions.requestScreenRecording()
            Permissions.openSettings(.screenRecording)
            Toast.show("Enable Screen Recording for Toolbox, then relaunch it", symbol: "exclamationmark.triangle.fill", duration: 3)
            return
        }
        starting = true
        let previousApp = NSWorkspace.shared.frontmostApplication
        Task {
            defer { starting = false }
            if fromMenu { try? await Task.sleep(for: .milliseconds(250)) } // let the menu fade out first
            let screen = ScreenCapture.screenUnderMouse()
            do {
                let image = try await ScreenCapture.captureScreen(screen)
                let s = CaptureSession(screen: screen, image: image, mode: mode, previousApp: previousApp, controller: self)
                session = s
                s.start()
            } catch {
                Toast.show("Capture failed: \(error.localizedDescription)", symbol: "xmark.octagon.fill", duration: 3)
            }
        }
    }

    func sessionEnded() { session = nil }

    // MARK: - Outputs

    func copy(_ image: NSImage) {
        lastImage = image
        ScreenCapture.copy(image)
        Toast.show("Copied to clipboard")
    }

    func save(_ image: NSImage) {
        lastImage = image
        let url = settings.saveFolder.appendingPathComponent(ScreenCapture.filename())
        guard ScreenCapture.write(image, to: url) else {
            Toast.show("Couldn't save to \(settings.saveFolder.lastPathComponent)", symbol: "xmark.octagon.fill")
            return
        }
        if settings.copyOnSave { ScreenCapture.copy(image) }
        Toast.show(settings.copyOnSave ? "Saved & copied — \(url.lastPathComponent)" : "Saved — \(url.lastPathComponent)")
    }

    func saveAs(_ image: NSImage) {
        lastImage = image
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = ScreenCapture.filename()
        panel.directoryURL = settings.saveFolder
        panel.level = .modalPanel
        if panel.runModal() == .OK, let url = panel.url {
            if ScreenCapture.write(image, to: url) { Toast.show("Saved — \(url.lastPathComponent)") }
        }
    }

    func pin(_ image: NSImage, frame: NSRect?) {
        lastImage = image
        let rect = frame ?? defaultPinFrame(for: image.size)
        let window = PinWindow(image: image, frame: rect)
        window.onClose = { [weak self] w in self?.pins.removeAll { $0 === w } }
        window.onSave = { [weak self] img in self?.save(img) }
        pins.append(window)
        window.orderFrontRegardless()
    }

    private func defaultPinFrame(for size: NSSize) -> NSRect {
        let screen = ScreenCapture.screenUnderMouse().visibleFrame
        let fit = min(1, screen.width * 0.6 / max(size.width, 1), screen.height * 0.6 / max(size.height, 1))
        let s = NSSize(width: size.width * fit, height: size.height * fit)
        let m = NSEvent.mouseLocation
        return NSRect(x: m.x - s.width / 2, y: m.y - s.height / 2, width: s.width, height: s.height)
    }

    func recognize(_ image: CGImage) {
        Task {
            let text = await ScreenCapture.recognizeText(in: image)
            if text.isEmpty {
                Toast.show("No text found", symbol: "text.magnifyingglass")
            } else {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(text, forType: .string)
                let lines = text.split(separator: "\n").count
                Toast.show("Copied text (\(lines) line\(lines == 1 ? "" : "s"))")
            }
        }
    }

    func startRecording(rect: CGRect, on screen: NSScreen) {
        guard #available(macOS 15.0, *) else { return }
        let recorder = (recorderBox as? ScreenRecorder) ?? ScreenRecorder()
        recorderBox = recorder
        recorder.onChange = { [weak self] in self?.onStatusChange?() }
        Task {
            do {
                try await recorder.start(rect: rect, screen: screen, folder: settings.saveFolder)
                let stopKey = settings.shortcut(for: .record)?.display ?? "the menu bar"
                Toast.show("Recording — press \(stopKey) to stop", symbol: "record.circle", duration: 2.5)
            } catch {
                Toast.show("Recording failed: \(error.localizedDescription)", symbol: "xmark.octagon.fill", duration: 3)
            }
        }
    }
}
