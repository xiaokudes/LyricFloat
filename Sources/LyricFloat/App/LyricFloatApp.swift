import SwiftUI

@main
struct LyricFloatApp: App {
    @StateObject private var settings: SettingsStore
    @StateObject private var model: AppModel

    init() {
        let settings = SettingsStore()
        let model = AppModel(settings: settings)
        _settings = StateObject(wrappedValue: settings)
        _model = StateObject(wrappedValue: model)

        Task { @MainActor in
            model.start()
        }
    }

    var body: some Scene {
        MenuBarExtra("浮词", systemImage: "music.note.list") {
            MenuContentView()
                .environmentObject(model)
                .environmentObject(settings)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environmentObject(settings)
        }
    }
}
