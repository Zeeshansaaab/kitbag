import AppKit
import AVFoundation
import CoreMedia
import ScreenCaptureKit

/// Records a screen area to .mov with ScreenCaptureKit's built-in file writer (macOS 15+).
@available(macOS 15.0, *)
@MainActor
final class ScreenRecorder: NSObject, SCRecordingOutputDelegate {
    var onChange: (() -> Void)?

    private var stream: SCStream?
    private var output: SCRecordingOutput?
    private var border: NSWindow?
    private var ticker: Timer?
    private var startDate: Date?
    private var fileURL: URL?

    var isRecording: Bool { stream != nil }

    var elapsedText: String? {
        guard let startDate else { return nil }
        let s = Int(Date().timeIntervalSince(startDate))
        return String(format: "● %d:%02d", s / 60, s % 60)
    }

    func start(rect: CGRect, screen: NSScreen, folder: URL) async throws {
        guard stream == nil else { return }
        let displayID = ScreenCapture.displayID(of: screen)
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw ScreenCapture.CaptureError.displayNotFound
        }
        let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])

        let scale = screen.backingScaleFactor
        let config = SCStreamConfiguration()
        // sourceRect is in display points with a top-left origin.
        config.sourceRect = CGRect(x: rect.minX, y: screen.frame.height - rect.maxY, width: rect.width, height: rect.height)
        config.width = max(2, Int(rect.width * scale) / 2 * 2) // H.264 wants even dimensions
        config.height = max(2, Int(rect.height * scale) / 2 * 2)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        config.showsCursor = true
        config.queueDepth = 6

        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("Recording \(ScreenCapture.timestamp()).mov")
        let recordingConfig = SCRecordingOutputConfiguration()
        recordingConfig.outputURL = url
        recordingConfig.outputFileType = .mov
        recordingConfig.videoCodecType = .h264

        let output = SCRecordingOutput(configuration: recordingConfig, delegate: self)
        let stream = SCStream(filter: filter, configuration: config, delegate: nil)
        try stream.addRecordingOutput(output)
        try await stream.startCapture()

        self.stream = stream
        self.output = output
        fileURL = url
        startDate = Date()
        showBorder(around: rect, on: screen)
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.onChange?() }
        }
        onChange?()
    }

    func stop() async {
        guard let stream else { return }
        try? await stream.stopCapture()
        self.stream = nil
        output = nil
        ticker?.invalidate()
        ticker = nil
        startDate = nil
        border?.orderOut(nil)
        border = nil
        onChange?()
    }

    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor in self.revealFile() }
    }

    nonisolated func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: any Error) {
        Task { @MainActor in
            Toast.show("Recording failed: \(error.localizedDescription)", symbol: "xmark.octagon.fill", duration: 3)
            await self.stop()
        }
    }

    private func revealFile() {
        guard let url = fileURL else { return }
        fileURL = nil
        NSWorkspace.shared.activateFileViewerSelecting([url])
        Toast.show("Recording saved")
    }

    private func showBorder(around rect: CGRect, on screen: NSScreen) {
        let frame = rect.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY).insetBy(dx: -3, dy: -3)
        let w = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.ignoresMouseEvents = true
        w.level = .screenSaver
        w.hasShadow = false
        w.isReleasedWhenClosed = false
        w.sharingType = .none // never in the recording itself
        w.collectionBehavior = [.canJoinAllSpaces, .stationary]
        let v = NSView(frame: NSRect(origin: .zero, size: frame.size))
        v.wantsLayer = true
        v.layer?.borderColor = NSColor.systemRed.cgColor
        v.layer?.borderWidth = 2
        v.layer?.cornerRadius = 3
        w.contentView = v
        w.orderFrontRegardless()
        border = w
    }
}
