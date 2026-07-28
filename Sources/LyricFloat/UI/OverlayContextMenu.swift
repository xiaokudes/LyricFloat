import AppKit
import SwiftUI

struct OverlayContextMenu: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        Group {
            Button {
                settings.locked.toggle()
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

            Menu("歌词同步") {
                Button {
                    settings.automaticSyncEnabled.toggle()
                } label: {
                    if settings.automaticSyncEnabled {
                        Label("自动同步", systemImage: "checkmark")
                    } else {
                        Text("自动同步")
                    }
                }
                Divider()
                if !settings.automaticSyncEnabled {
                    Button("歌词提前 0.25 秒") {
                        settings.adjustLyricOffset(by: 0.25)
                    }
                    Button("歌词延后 0.25 秒") {
                        settings.adjustLyricOffset(by: -0.25)
                    }
                    Divider()
                    Text("手动：\(settings.lyricOffset, format: .number.precision(.fractionLength(2)).sign(strategy: .always())) 秒")
                }
                Button("恢复自动同步") {
                    settings.resetLyricOffset()
                }
            }

            Menu("背景透明度") {
                opacityButton("完全透明", value: 0)
                opacityButton("轻微背景（25%）", value: 0.25)
                opacityButton("默认背景（55%）", value: 0.55)
                opacityButton("明显背景（80%）", value: 0.80)
                opacityButton("不透明（100%）", value: 1)
            }

            Menu("歌词字号") {
                fontButton("小", value: 19)
                fontButton("默认", value: 24)
                fontButton("大", value: 30)
                fontButton("特大", value: 36)
            }

            Menu("歌词颜色") {
                ForEach(LyricColorStyle.allCases) { style in
                    Button {
                        settings.lyricColorStyle = style
                    } label: {
                        if settings.lyricColorStyle == style {
                            Label(style.displayName, systemImage: "checkmark")
                        } else {
                            Text(style.displayName)
                        }
                    }
                }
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

            Divider()

            Button {
                model.refreshLyrics()
            } label: {
                Label("重新获取歌词", systemImage: "arrow.clockwise")
            }
            .disabled(model.currentTrack == nil)

            Button {
                model.importLRC()
            } label: {
                Label("为当前歌曲导入 LRC…", systemImage: "square.and.arrow.down")
            }
            .disabled(model.currentTrack == nil)

            Divider()

            Button {
                AppWindowActions.openSettings(settings: settings)
            } label: {
                Label("打开完整设置…", systemImage: "gearshape")
            }

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Label("退出浮词（⌘Q）", systemImage: "power")
            }
            .keyboardShortcut("q")
        }
    }

    private func opacityButton(_ title: String, value: Double) -> some View {
        Button {
            settings.backgroundOpacity = value
        } label: {
            if abs(settings.backgroundOpacity - value) < 0.01 {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }

    private func fontButton(_ title: String, value: Double) -> some View {
        Button {
            settings.fontSize = value
        } label: {
            if abs(settings.fontSize - value) < 0.01 {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }
}
