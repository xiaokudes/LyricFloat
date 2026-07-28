import Foundation
import ServiceManagement

enum LyricColorStyle: String, CaseIterable, Identifiable {
    case automatic
    case white
    case black
    case pink
    case blue
    case green
    case yellow

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .automatic: return "自动"
        case .white: return "白色"
        case .black: return "黑色"
        case .pink: return "粉色"
        case .blue: return "蓝色"
        case .green: return "绿色"
        case .yellow: return "黄色"
        }
    }
}

@MainActor
final class SettingsStore: ObservableObject {
    private enum Key {
        static let showOverlay = "showOverlay"
        static let locked = "overlayLocked"
        static let fontSize = "fontSize"
        static let backgroundOpacity = "backgroundOpacity"
        static let lyricOffset = "lyricOffset"
        static let automaticSyncEnabled = "automaticSyncEnabled"
        static let recoveredHiddenOverlayV12 = "recoveredHiddenOverlayV12"
        static let clickThrough = "clickThrough"
        static let migratedInteractionV13 = "migratedInteractionV13"
        static let translationEnabled = "translationEnabled"
        static let lyricColorStyle = "lyricColorStyle"
    }

    @Published var showOverlay: Bool {
        didSet { defaults.set(showOverlay, forKey: Key.showOverlay) }
    }
    @Published var locked: Bool {
        didSet { defaults.set(locked, forKey: Key.locked) }
    }
    @Published var clickThrough: Bool {
        didSet { defaults.set(clickThrough, forKey: Key.clickThrough) }
    }
    @Published var fontSize: Double {
        didSet { defaults.set(fontSize, forKey: Key.fontSize) }
    }
    @Published var backgroundOpacity: Double {
        didSet { defaults.set(backgroundOpacity, forKey: Key.backgroundOpacity) }
    }
    @Published var lyricOffset: Double {
        didSet { defaults.set(lyricOffset, forKey: Key.lyricOffset) }
    }
    @Published var automaticSyncEnabled: Bool {
        didSet { defaults.set(automaticSyncEnabled, forKey: Key.automaticSyncEnabled) }
    }
    @Published var translationEnabled: Bool {
        didSet { defaults.set(translationEnabled, forKey: Key.translationEnabled) }
    }
    @Published var lyricColorStyle: LyricColorStyle {
        didSet { defaults.set(lyricColorStyle.rawValue, forKey: Key.lyricColorStyle) }
    }
    @Published private(set) var launchAtLogin: Bool
    @Published private(set) var loginItemError: String?

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let needsInteractionMigration = !defaults.bool(forKey: Key.migratedInteractionV13)
        self.showOverlay = true
        self.locked = needsInteractionMigration
            ? false
            : (defaults.object(forKey: Key.locked) as? Bool ?? false)
        self.clickThrough = needsInteractionMigration
            ? false
            : (defaults.object(forKey: Key.clickThrough) as? Bool ?? false)
        self.fontSize = defaults.object(forKey: Key.fontSize) as? Double ?? 24
        self.backgroundOpacity = defaults.object(forKey: Key.backgroundOpacity) as? Double ?? 0.22
        self.lyricOffset = defaults.object(forKey: Key.lyricOffset) as? Double ?? 0.35
        self.automaticSyncEnabled = defaults.object(forKey: Key.automaticSyncEnabled) as? Bool ?? true
        self.translationEnabled = defaults.object(forKey: Key.translationEnabled) as? Bool ?? false
        self.lyricColorStyle = LyricColorStyle(
            rawValue: defaults.string(forKey: Key.lyricColorStyle) ?? ""
        ) ?? .white
        self.launchAtLogin = SMAppService.mainApp.status == .enabled

        defaults.set(true, forKey: Key.showOverlay)
        if needsInteractionMigration {
            defaults.set(false, forKey: Key.locked)
            defaults.set(false, forKey: Key.clickThrough)
            defaults.set(true, forKey: Key.migratedInteractionV13)
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        loginItemError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = SMAppService.mainApp.status == .enabled
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            loginItemError = "无法更新登录项：\(error.localizedDescription)"
        }
    }

    func resetAppearance() {
        fontSize = 24
        backgroundOpacity = 0.55
        lyricColorStyle = .white
    }

    func adjustLyricOffset(by amount: Double) {
        lyricOffset = min(3, max(-3, lyricOffset + amount))
    }

    func resetLyricOffset() {
        lyricOffset = 0
        automaticSyncEnabled = true
    }
}
