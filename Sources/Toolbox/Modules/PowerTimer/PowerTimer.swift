import AppKit

/// Sleep / shut down / restart after a delay; countdown shows in the menu bar.
@MainActor
final class PowerTimer {
    enum Action: String, CaseIterable {
        case sleep = "Sleep"
        case shutDown = "Shut Down"
        case restart = "Restart"
    }

    var onTick: (() -> Void)?
    private(set) var action: Action?
    private(set) var fireDate: Date?
    private var timer: Timer?

    var remainingText: String? {
        guard let fireDate else { return nil }
        let s = max(0, Int(fireDate.timeIntervalSinceNow))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }

    var statusDescription: String? {
        guard let action, let remainingText else { return nil }
        return "\(action.rawValue) in \(remainingText)"
    }

    func schedule(_ action: Action, minutes: Int) {
        cancel()
        self.action = action
        fireDate = Date().addingTimeInterval(TimeInterval(minutes * 60))
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        onTick?()
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
        action = nil
        fireDate = nil
        onTick?()
    }

    private func tick() {
        guard let fireDate, let action else { return }
        if fireDate.timeIntervalSinceNow <= 0 {
            cancel()
            perform(action)
        } else {
            onTick?()
        }
    }

    private func perform(_ action: Action) {
        switch action {
        case .sleep:
            run("/usr/bin/pmset", ["sleepnow"])
        case .shutDown:
            run("/usr/bin/osascript", ["-e", "tell application \"System Events\" to shut down"])
        case .restart:
            run("/usr/bin/osascript", ["-e", "tell application \"System Events\" to restart"])
        }
    }

    private func run(_ path: String, _ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        do { try p.run() } catch { NSLog("Toolbox: power action failed: \(error)") }
    }
}
