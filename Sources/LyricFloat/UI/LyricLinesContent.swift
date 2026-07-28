import SwiftUI

struct LyricLinesContent: View {
    @EnvironmentObject private var settings: SettingsStore

    let primary: String
    let secondary: String

    var body: some View {
        VStack(spacing: 7) {
            ZStack {
                primaryText
                    .id(primary)
                    .transition(
                        .asymmetric(
                            insertion: .opacity.combined(with: .offset(y: 5)),
                            removal: .opacity.combined(with: .offset(y: -5))
                        )
                    )
            }
            .frame(maxWidth: .infinity)
            .animation(.easeOut(duration: 0.20), value: primary)

            ZStack {
                secondaryText
                    .id(secondary)
                    .transition(.opacity)
            }
            .frame(maxWidth: .infinity)
            .animation(.easeOut(duration: 0.16), value: secondary)
        }
    }

    private var primaryText: some View {
        Text(primary.isEmpty ? "♪" : primary)
            .font(.system(size: settings.fontSize, weight: .semibold, design: .rounded))
            .foregroundStyle(lyricColor)
            .lineLimit(1)
            .minimumScaleFactor(0.62)
            .shadow(color: contrastShadow.opacity(0.85), radius: 1.4, x: 0, y: 1)
    }

    private var secondaryText: some View {
        Text(secondary.isEmpty ? " " : secondary)
            .font(.system(size: max(13, settings.fontSize * 0.70), weight: .medium, design: .rounded))
            .foregroundStyle(lyricColor.opacity(0.76))
            .lineLimit(1)
            .minimumScaleFactor(0.62)
            .shadow(color: contrastShadow.opacity(0.72), radius: 1.2, x: 0, y: 1)
    }

    private var lyricColor: Color {
        switch settings.lyricColorStyle {
        case .automatic: return .primary
        case .white: return .white
        case .black: return .black
        case .pink: return Color(red: 1.0, green: 0.48, blue: 0.72)
        case .blue: return Color(red: 0.42, green: 0.72, blue: 1.0)
        case .green: return Color(red: 0.42, green: 0.92, blue: 0.66)
        case .yellow: return Color(red: 1.0, green: 0.86, blue: 0.34)
        }
    }

    private var contrastShadow: Color {
        settings.lyricColorStyle == .black ? .white : .black
    }
}
