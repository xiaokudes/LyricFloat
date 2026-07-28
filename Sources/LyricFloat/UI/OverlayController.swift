import AppKit
import Combine
import SwiftUI

private final class InteractiveLyricsPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown || event.type == .rightMouseDown {
            NSApplication.shared.activate(ignoringOtherApps: true)
            makeKey()
        }
        super.sendEvent(event)
    }
}

@MainActor
final class OverlayController: NSObject, NSWindowDelegate {
    private let panel: InteractiveLyricsPanel
    private let unlockPanel: NSPanel
    private let settings: SettingsStore
    private var cancellables = Set<AnyCancellable>()
    private var keyMonitor: Any?
    private var isConstrainingFrame = false

    init(model: AppModel, settings: SettingsStore) {
        self.settings = settings

        let panel = InteractiveLyricsPanel(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 118),
            styleMask: [.borderless, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        let unlockPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 112, height: 34),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.panel = panel
        self.unlockPanel = unlockPanel
        super.init()

        panel.delegate = self
        panel.title = "浮词"
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.minSize = NSSize(width: 430, height: 96)
        panel.maxSize = NSSize(width: 1_300, height: 230)
        panel.contentView = NSHostingView(
            rootView: LyricOverlayView()
                .environmentObject(model)
                .environmentObject(settings)
        )

        let restored = panel.setFrameUsingName("LyricFloatOverlayFrame")
        panel.setFrameAutosaveName("LyricFloatOverlayFrame")
        if !restored {
            positionAtBottomCenter()
        }
        constrainPanelToVisibleScreen()

        configureUnlockPanel()

        settings.$locked
            .removeDuplicates()
            .sink { [weak self] locked in
                self?.applyLock(locked)
            }
            .store(in: &cancellables)

        settings.$clickThrough
            .removeDuplicates()
            .sink { [weak self] enabled in
                self?.applyClickThrough(enabled)
            }
            .store(in: &cancellables)

        settings.$backgroundOpacity
            .removeDuplicates()
            .sink { [weak self] opacity in
                self?.panel.hasShadow = opacity > 0.05
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(
            for: NSApplication.didChangeScreenParametersNotification
        )
        .sink { [weak self] _ in
            self?.constrainPanelToVisibleScreen()
        }
        .store(in: &cancellables)

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.modifierFlags.contains(.command),
               event.charactersIgnoringModifiers?.lowercased() == "q" {
                NSApplication.shared.terminate(nil)
                return nil
            }
            return event
        }

        applyLock(settings.locked)
        applyClickThrough(settings.clickThrough)
        panel.hasShadow = settings.backgroundOpacity > 0.05
    }

    deinit {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
    }

    func showIfNeeded() {
        settings.showOverlay = true
        panel.orderFrontRegardless()
        if settings.clickThrough {
            showUnlockPanel()
        }
    }

    private func applyLock(_ locked: Bool) {
        panel.isMovableByWindowBackground = !locked
        panel.styleMask = locked
            ? [.borderless, .fullSizeContentView]
            : [.borderless, .resizable, .fullSizeContentView]
    }

    private func applyClickThrough(_ enabled: Bool) {
        panel.ignoresMouseEvents = enabled
        if enabled {
            showUnlockPanel()
        } else {
            unlockPanel.orderOut(nil)
        }
    }

    private func configureUnlockPanel() {
        unlockPanel.level = NSWindow.Level(
            rawValue: NSWindow.Level.floating.rawValue + 1
        )
        unlockPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        unlockPanel.hidesOnDeactivate = false
        unlockPanel.isReleasedWhenClosed = false
        unlockPanel.isOpaque = false
        unlockPanel.backgroundColor = .clear
        unlockPanel.hasShadow = true

        let button = NSButton(
            title: "解除穿透",
            target: self,
            action: #selector(disableClickThrough)
        )
        button.frame = NSRect(x: 2, y: 2, width: 108, height: 30)
        button.bezelStyle = .rounded
        button.image = NSImage(
            systemSymbolName: "cursorarrow.click.2",
            accessibilityDescription: "解除鼠标穿透"
        )
        button.imagePosition = .imageLeading

        let content = NSView(frame: NSRect(x: 0, y: 0, width: 112, height: 34))
        content.addSubview(button)
        unlockPanel.contentView = content
    }

    @objc
    private func disableClickThrough() {
        settings.clickThrough = false
        NSApplication.shared.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    private func showUnlockPanel() {
        repositionUnlockPanel()
        unlockPanel.orderFrontRegardless()
    }

    private func repositionUnlockPanel() {
        var origin = NSPoint(
            x: panel.frame.maxX - unlockPanel.frame.width,
            y: panel.frame.maxY + 6
        )
        if let screen = panel.screen ?? NSScreen.main,
           origin.y + unlockPanel.frame.height > screen.visibleFrame.maxY {
            origin.y = panel.frame.maxY - unlockPanel.frame.height - 8
        }
        unlockPanel.setFrameOrigin(origin)
    }

    private func positionAtBottomCenter() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        let origin = NSPoint(
            x: visible.midX - panel.frame.width / 2,
            y: visible.minY
        )
        panel.setFrameOrigin(origin)
    }

    private func constrainPanelToVisibleScreen() {
        guard !isConstrainingFrame else { return }
        guard let screen = bestScreen(for: panel.frame) else { return }

        let visible = screen.visibleFrame
        let frame = WindowFrameConstraint.constrain(
            panel.frame,
            to: visible,
            minimumSize: panel.minSize
        )

        guard frame != panel.frame else { return }
        isConstrainingFrame = true
        panel.setFrame(frame, display: true)
        isConstrainingFrame = false
    }

    private func bestScreen(for frame: NSRect) -> NSScreen? {
        if NSEvent.pressedMouseButtons != 0 {
            let mouseLocation = NSEvent.mouseLocation
            if let screenUnderMouse = NSScreen.screens.first(where: {
                $0.frame.contains(mouseLocation)
            }) {
                return screenUnderMouse
            }
        }
        if let current = panel.screen {
            return current
        }
        return NSScreen.screens.max { first, second in
            first.visibleFrame.intersection(frame).area
                < second.visibleFrame.intersection(frame).area
        } ?? NSScreen.main
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        settings.showOverlay = true
        return false
    }

    func windowDidMove(_ notification: Notification) {
        constrainPanelToVisibleScreen()
        if settings.clickThrough {
            repositionUnlockPanel()
        }
    }

    func windowDidResize(_ notification: Notification) {
        constrainPanelToVisibleScreen()
        if settings.clickThrough {
            repositionUnlockPanel()
        }
    }
}

private extension NSRect {
    var area: CGFloat {
        guard !isNull, !isEmpty else { return 0 }
        return width * height
    }
}
