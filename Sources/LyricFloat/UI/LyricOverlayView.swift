import SwiftUI

struct LyricOverlayView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        LyricLinesContent(
            primary: model.currentLine,
            secondary: translatedSecondary
        )
        .environmentObject(settings)
        .background {
            if #available(macOS 15.0, *), settings.translationEnabled {
                TranslationDriverView()
                    .environmentObject(model)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color.black.opacity(0.28))
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.13), lineWidth: 0.7)
            }
            .opacity(settings.backgroundOpacity)
        }
        .padding(7)
        .contextMenu {
            OverlayContextMenu()
                .environmentObject(model)
                .environmentObject(settings)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("当前歌词")
        .accessibilityValue("\(model.currentLine) \(model.nextLine)")
    }

    private var translatedSecondary: String {
        guard settings.translationEnabled,
              model.status == .ready,
              !model.currentTranslation.isEmpty else {
            return model.nextLine
        }
        return model.currentTranslation
    }
}
