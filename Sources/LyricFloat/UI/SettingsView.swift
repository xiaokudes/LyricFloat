import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        Form {
            Section("窗口控制") {
                Toggle("锁定位置与大小", isOn: $settings.locked)
                Toggle("鼠标点击穿透", isOn: $settings.clickThrough)

                HStack {
                    Label("所有桌面空间显示", systemImage: "checkmark.circle.fill")
                    Spacer()
                    Text("已开启")
                        .foregroundStyle(.secondary)
                }

                Text("未锁定时可拖动歌词背景移动位置、拖动窗口边缘缩放。锁定只固定位置和大小，仍可右键解锁。鼠标穿透是独立功能，开启后请点击歌词右上方的“解除穿透”按钮恢复操作。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("歌词同步") {
                Toggle("自动同步（推荐）", isOn: $settings.automaticSyncEnabled)

                Text("自动平滑 Apple Music 的播放时钟，并根据每句长度计算切换点。切歌、暂停和拖动进度后会自动重新校准，通常无需手动调整。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if !settings.automaticSyncEnabled {
                    HStack {
                        Text("手动微调")
                        Slider(value: $settings.lyricOffset, in: -3...3, step: 0.05)
                        Text("\(settings.lyricOffset, format: .number.precision(.fractionLength(2)).sign(strategy: .always())) 秒")
                            .monospacedDigit()
                            .frame(width: 72, alignment: .trailing)
                    }

                    Text("仅在关闭自动同步后生效：歌词慢时调大正值，歌词快时调成负值。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Button("恢复自动同步") {
                    settings.resetLyricOffset()
                }
            }

            Section("自动翻译") {
                if #available(macOS 15.0, *) {
                    Toggle("自动翻译为简体中文", isOn: $settings.translationEnabled)
                    Text("后台预取后续 12 句，换行不会中断翻译，也不影响原歌词同步。短句或语言不确定时会静默保留原文；首次翻译明确语言时，系统可能询问是否下载对应语言模型。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("自动翻译需要 macOS 15 或更高版本。")
                        .foregroundStyle(.secondary)
                }
            }

            Section("外观") {
                HStack {
                    Text("当前行字号")
                    Slider(value: $settings.fontSize, in: 17...38, step: 1)
                    Text("\(Int(settings.fontSize))")
                        .monospacedDigit()
                        .frame(width: 28, alignment: .trailing)
                }

                HStack {
                    Text("背景不透明度")
                    Slider(value: $settings.backgroundOpacity, in: 0...1)
                    Text("\(Int(settings.backgroundOpacity * 100))%")
                        .monospacedDigit()
                        .frame(width: 40, alignment: .trailing)
                }

                Picker("歌词颜色", selection: $settings.lyricColorStyle) {
                    ForEach(LyricColorStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }

                Text("设为 0% 时背景完全透明，歌词文字仍保持原有亮度。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button("恢复默认外观") {
                    settings.resetAppearance()
                }
            }

            Section("启动") {
                Toggle(
                    "登录 Mac 时启动浮词",
                    isOn: Binding(
                        get: { settings.launchAtLogin },
                        set: { settings.setLaunchAtLogin($0) }
                    )
                )
                if let error = settings.loginItemError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section("退出") {
                Button("退出浮词") {
                    NSApplication.shared.terminate(nil)
                }
                .keyboardShortcut("q")

                Text("点击一次歌词窗口后，也可以直接按 Command+Q 退出。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("隐私") {
                Text("浮词只读取 Apple Music 的歌曲元数据和播放位置。查找歌词时会将歌曲名、歌手、专辑和时长发送给 LRCLIB；不会录制或上传音频。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding(14)
        .frame(width: 600, height: 720)
    }
}
