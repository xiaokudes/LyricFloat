import AppKit
import SwiftUI

struct MenuContentView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let track = model.currentTrack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.headline)
                        .lineLimit(1)
                    Text(track.displayArtist)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                Label("等待 Apple Music", systemImage: "music.note")
                    .foregroundStyle(.secondary)
            }

            if model.status != .ready {
                Text(model.status.message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let source = model.lyricSource {
                Text(sourceDescription(source))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            HStack {
                Text(
                    settings.automaticSyncEnabled
                        ? "同步：自动"
                        : "同步 \(settings.lyricOffset, format: .number.precision(.fractionLength(2)).sign(strategy: .always())) 秒"
                )
                Spacer()
                Text("背景 \(Int(settings.backgroundOpacity * 100))%")
            }
            .font(.caption2)
            .foregroundStyle(.tertiary)

            Divider()

            Button {
                model.toggleLock()
            } label: {
                Label(
                    settings.locked ? "解锁位置与大小" : "锁定位置与大小",
                    systemImage: settings.locked ? "lock.open" : "lock"
                )
            }

            Button {
                model.toggleClickThrough()
            } label: {
                Label(
                    settings.clickThrough ? "关闭鼠标穿透" : "开启鼠标穿透",
                    systemImage: settings.clickThrough ? "cursorarrow.click.2" : "cursorarrow.rays"
                )
            }

            Divider()

            Button {
                settings.automaticSyncEnabled.toggle()
            } label: {
                Label(
                    settings.automaticSyncEnabled ? "关闭自动同步" : "开启自动同步",
                    systemImage: settings.automaticSyncEnabled ? "waveform.badge.magnifyingglass" : "waveform"
                )
            }

            if #available(macOS 15.0, *) {
                Button {
                    settings.translationEnabled.toggle()
                } label: {
                    Label(
                        settings.translationEnabled ? "关闭中文翻译" : "自动翻译为中文",
                        systemImage: "character.bubble"
                    )
                }
            }

            Button {
                model.refreshLyrics()
            } label: {
                Label("重新获取歌词", systemImage: "arrow.clockwise")
            }
            .disabled(model.currentTrack == nil)

            Button {
                model.importLRC()
            } label: {
                Label("导入本地 LRC…", systemImage: "square.and.arrow.down")
            }
            .disabled(model.currentTrack == nil)

            Divider()

            Button {
                AppWindowActions.openSettings(settings: settings)
            } label: {
                Label("设置…", systemImage: "gearshape")
            }
            .keyboardShortcut(",")

            Text("提示：锁定后仍可右键；穿透后请点歌词旁的“解除穿透”")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Label("退出浮词（⌘Q）", systemImage: "power")
            }
            .keyboardShortcut("q")
        }
        .padding(12)
        .frame(width: 288)
    }

    private func sourceDescription(_ source: LyricSource) -> String {
        switch source {
        case .online, .lrclib: return "歌词来源：LRCLIB"
        case .netease: return "歌词来源：网易云同步歌词"
        case .cache: return "歌词来源：本地缓存"
        case .local: return "歌词来源：本地 LRC"
        case .appleMusic: return "歌词来源：Apple Music（智能估时）"
        }
    }

}
