import AppKit
import Carbon

enum HotKeyAction: String, CaseIterable, Identifiable {
    case switcher, clipboard, screenshotArea, screenshotFull, ocr, record, pinLast

    var id: String { rawValue }

    var title: String {
        switch self {
        case .switcher: "Window switcher"
        case .clipboard: "Clipboard history"
        case .screenshotArea: "Screenshot area (annotate)"
        case .screenshotFull: "Screenshot full screen (annotate)"
        case .ocr: "Copy text from screen (OCR)"
        case .record: "Record area (press again to stop)"
        case .pinLast: "Pin last capture"
        }
    }

    var defaultShortcut: Shortcut? {
        switch self {
        case .switcher: Shortcut(keyCode: kVK_Tab, modifiers: optionKey)
        case .clipboard: Shortcut(keyCode: kVK_ANSI_V, modifiers: cmdKey | shiftKey)
        case .screenshotArea: Shortcut(keyCode: kVK_ANSI_2, modifiers: cmdKey | shiftKey)
        case .screenshotFull: Shortcut(keyCode: kVK_ANSI_1, modifiers: cmdKey | shiftKey)
        case .ocr: Shortcut(keyCode: kVK_ANSI_O, modifiers: controlKey | optionKey | cmdKey)
        case .record: Shortcut(keyCode: kVK_ANSI_8, modifiers: cmdKey | shiftKey)
        case .pinLast: Shortcut(keyCode: kVK_ANSI_9, modifiers: cmdKey | shiftKey)
        }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let defaults = UserDefaults.standard

    /// Only user changes are stored; a value of `nil` means "disabled", a missing key means "default".
    @Published private var overrides: [String: Shortcut?] = [:]

    @Published var saveFolder: URL {
        didSet { defaults.set(saveFolder.path, forKey: "saveFolder") }
    }

    @Published var copyOnSave: Bool {
        didSet { defaults.set(copyOnSave, forKey: "copyOnSave") }
    }

    private init() {
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        saveFolder = defaults.string(forKey: "saveFolder").map { URL(fileURLWithPath: $0) } ?? desktop
        copyOnSave = defaults.object(forKey: "copyOnSave") as? Bool ?? true
        if let data = defaults.data(forKey: "shortcuts"),
           let decoded = try? JSONDecoder().decode([String: Shortcut?].self, from: data) {
            overrides = decoded
        }
    }

    func shortcut(for action: HotKeyAction) -> Shortcut? {
        if let override = overrides[action.rawValue] { return override }
        return action.defaultShortcut
    }

    /// Assigning a shortcut already used by another action moves it (the other one becomes disabled).
    func setShortcut(_ shortcut: Shortcut?, for action: HotKeyAction) {
        if let shortcut {
            for other in HotKeyAction.allCases where other != action && self.shortcut(for: other) == shortcut {
                overrides[other.rawValue] = .some(nil)
            }
        }
        overrides[action.rawValue] = .some(shortcut)
        persist()
    }

    func resetShortcut(_ action: HotKeyAction) {
        overrides.removeValue(forKey: action.rawValue)
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(overrides) { defaults.set(data, forKey: "shortcuts") }
    }
}
