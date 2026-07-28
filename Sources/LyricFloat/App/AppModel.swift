import AppKit
import Foundation

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var currentTrack: TrackInfo?
    @Published private(set) var currentLine = ""
    @Published private(set) var nextLine = ""
    @Published private(set) var currentTranslation = ""
    @Published private(set) var status: LyricDisplayStatus = .waiting
    @Published private(set) var lyricSource: LyricSource?

    let settings: SettingsStore

    private let musicProvider: MusicPlaybackProviding
    private let lyricsProvider: LyricsProviding
    private let lyricsService: LyricsService?
    private let lrcParser = LRCParser()
    private let plainLyricsBuilder = PlainLyricsBuilder()
    private var synchronizer = PlaybackSynchronizer()
    private var document: LyricDocument?
    private var pollingTask: Task<Void, Never>?
    private var lyricsTask: Task<Void, Never>?
    private var displayTimer: Timer?
    private var overlayController: OverlayController?
    private var translationCache: [String: String] = [:]
    private var lineStabilizer = LineDisplayStabilizer()
    private var lastAutomaticSyncEnabled: Bool?
    private var lastManualOffset: TimeInterval?
    private var started = false

    init(
        settings: SettingsStore,
        musicProvider: MusicPlaybackProviding? = nil,
        lyricsProvider: LyricsProviding? = nil
    ) {
        self.settings = settings
        self.musicProvider = musicProvider ?? AppleMusicBridge()
        if let lyricsProvider {
            self.lyricsProvider = lyricsProvider
            self.lyricsService = lyricsProvider as? LyricsService
        } else {
            let service = LyricsService()
            self.lyricsProvider = service
            self.lyricsService = service
        }
    }

    deinit {
        pollingTask?.cancel()
        lyricsTask?.cancel()
        displayTimer?.invalidate()
    }

    func start() {
        guard !started else { return }
        started = true
        settings.showOverlay = true

        overlayController = OverlayController(model: self, settings: settings)
        overlayController?.showIfNeeded()

        displayTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updateDisplayedLines()
            }
        }

        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.pollAppleMusic()
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
    }

    func toggleLock() {
        settings.locked.toggle()
    }

    func toggleClickThrough() {
        settings.clickThrough.toggle()
    }

    func refreshLyrics() {
        guard let track = currentTrack else { return }
        loadLyrics(for: track, forceRefresh: true)
    }

    func importLRC() {
        guard let track = currentTrack, let lyricsService else {
            updateStatus(.failed("请先在 Apple Music 中播放一首歌曲"))
            return
        }

        let panel = NSOpenPanel()
        panel.title = "为《\(track.title)》导入同步歌词"
        panel.message = "请选择包含时间戳的 UTF-8 LRC 文件"
        panel.allowedContentTypes = [.init(filenameExtension: "lrc")!]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let contents = try String(contentsOf: url, encoding: .utf8)
            lyricsTask?.cancel()
            lyricsTask = Task { [weak self] in
                do {
                    let imported = try await lyricsService.importLRC(contents: contents, for: track)
                    guard !Task.isCancelled else { return }
                    self?.apply(imported, ifCurrent: track)
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.updateStatus(.failed(error.localizedDescription))
                }
            }
        } catch {
            updateStatus(.failed("无法读取歌词文件：\(error.localizedDescription)"))
        }
    }

    private func pollAppleMusic() {
        do {
            let requestStartedAt = ProcessInfo.processInfo.systemUptime
            let snapshot = try musicProvider.snapshot()
            let requestFinishedAt = ProcessInfo.processInfo.systemUptime
            // Apple Music's position is sampled while AppleScript is executing,
            // so anchoring it at completion makes the local clock lag by the
            // entire query duration. The midpoint is the closest unbiased sample.
            synchronizer.update(
                snapshot,
                at: (requestStartedAt + requestFinishedAt) / 2
            )

            guard let track = snapshot.track else {
                if currentTrack != nil {
                    currentTrack = nil
                    resetTranslationCache()
                    resetLineTracking()
                }
                document = nil
                if lyricSource != nil {
                    lyricSource = nil
                }
                updateStatus(.musicUnavailable)
                updateDisplayedLines()
                return
            }

            let changed = currentTrack?.lookupKey != track.lookupKey
            if changed {
                currentTrack = track
                resetTranslationCache()
                resetLineTracking()
                document = nil
                if lyricSource != nil {
                    lyricSource = nil
                }
                updateLineText(current: "", next: "")
                loadLyrics(for: track, forceRefresh: false)
            } else if currentTrack != track {
                currentTrack = track
            }
        } catch AppleMusicBridgeError.permissionDenied {
            updateStatus(.permissionDenied)
            updateLineText(current: "", next: "")
        } catch {
            updateStatus(.failed(error.localizedDescription))
            updateLineText(current: "", next: "")
        }
    }

    private func loadLyrics(for track: TrackInfo, forceRefresh: Bool) {
        lyricsTask?.cancel()
        updateStatus(.loading)

        lyricsTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await lyricsProvider.lyrics(for: track, forceRefresh: forceRefresh)
                guard !Task.isCancelled else { return }
                switch result {
                case .found(let document):
                    apply(document, ifCurrent: track)
                case .notFound:
                    guard currentTrack?.lookupKey == track.lookupKey else { return }
                    if let embedded = appleMusicLyricsDocument(for: track) {
                        apply(embedded, ifCurrent: track)
                        return
                    }
                    self.document = nil
                    if lyricSource != nil {
                        lyricSource = nil
                    }
                    updateStatus(.notFound)
                    updateDisplayedLines()
                }
            } catch LyricsClientError.network {
                guard !Task.isCancelled, currentTrack?.lookupKey == track.lookupKey else { return }
                if let embedded = appleMusicLyricsDocument(for: track) {
                    apply(embedded, ifCurrent: track)
                    return
                }
                document = nil
                if lyricSource != nil {
                    lyricSource = nil
                }
                updateStatus(.networkError)
                updateDisplayedLines()
            } catch {
                guard !Task.isCancelled, currentTrack?.lookupKey == track.lookupKey else { return }
                document = nil
                if lyricSource != nil {
                    lyricSource = nil
                }
                updateStatus(.failed(error.localizedDescription))
                updateDisplayedLines()
            }
        }
    }

    private func apply(_ document: LyricDocument, ifCurrent track: TrackInfo) {
        guard currentTrack?.lookupKey == track.lookupKey else { return }
        self.document = document
        if let translations = document.translations, !translations.isEmpty {
            translationCache.merge(translations) { _, new in new }
        }
        resetLineTracking()
        if lyricSource != document.source {
            lyricSource = document.source
        }
        updateStatus(.ready)
        updateDisplayedLines()
    }

    private func appleMusicLyricsDocument(for track: TrackInfo) -> LyricDocument? {
        let fetched: String?
        do {
            fetched = try musicProvider.currentTrackLyrics()
        } catch {
            return nil
        }
        guard let contents = fetched,
              !contents.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        if let timed = try? lrcParser.parse(
            contents,
            trackKey: track.lookupKey,
            source: .appleMusic
        ) {
            return timed
        }

        return plainLyricsBuilder.build(
            contents,
            trackKey: track.lookupKey,
            source: .appleMusic,
            duration: track.duration
        )
    }

    private func updateDisplayedLines() {
        guard status == .ready, let document else {
            updateLineText(
                current: status.message,
                next: currentTrack.map { "\($0.displayArtist) · \($0.title)" } ?? ""
            )
            return
        }

        let position = synchronizer.position()
        if let index = stableDisplayLineIndex(in: document, at: position) {
            updateLineText(
                current: document.lines[index].displayText,
                next: document.lines.indices.contains(index + 1)
                    ? document.lines[index + 1].displayText
                    : ""
            )
        } else {
            updateLineText(
                current: currentTrack?.title ?? "♪",
                next: document.lines.first?.displayText ?? ""
            )
        }
    }

    private func updateStatus(_ newStatus: LyricDisplayStatus) {
        if status != newStatus {
            status = newStatus
        }
    }

    private func updateLineText(current: String, next: String) {
        if currentLine != current {
            currentLine = current
            let translated = translationCache[current] ?? ""
            if currentTranslation != translated {
                currentTranslation = translated
            }
        }
        if nextLine != next {
            nextLine = next
        }
    }

    private func stableDisplayLineIndex(
        in document: LyricDocument,
        at position: TimeInterval
    ) -> Int? {
        if lastAutomaticSyncEnabled != settings.automaticSyncEnabled
            || lastManualOffset != settings.lyricOffset {
            resetLineTracking()
            lastAutomaticSyncEnabled = settings.automaticSyncEnabled
            lastManualOffset = settings.lyricOffset
        }

        let desiredIndex: Int?
        if settings.automaticSyncEnabled {
            desiredIndex = document.anticipatedLineIndex(
                at: position,
                enabled: true
            )
        } else {
            desiredIndex = document.lineIndex(
                at: position,
                offset: settings.lyricOffset
            )
        }
        return lineStabilizer.resolve(
            desiredIndex: desiredIndex,
            at: position
        )
    }

    private func resetLineTracking() {
        lineStabilizer.reset()
        lastAutomaticSyncEnabled = settings.automaticSyncEnabled
        lastManualOffset = settings.lyricOffset
    }

    func translation(for source: String) -> String? {
        translationCache[source]
    }

    func storeTranslation(_ target: String, for source: String) {
        let normalized = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return }

        if translationCache.count >= 500, translationCache[source] == nil {
            translationCache.removeAll(keepingCapacity: true)
        }
        translationCache[source] = normalized
        if currentLine == source, currentTranslation != normalized {
            currentTranslation = normalized
        }
    }

    func resetTranslationCache() {
        translationCache.removeAll(keepingCapacity: true)
        if !currentTranslation.isEmpty {
            currentTranslation = ""
        }
    }

    func translationCandidates(limit: Int = 12) -> [String] {
        guard status == .ready, let document, !document.lines.isEmpty else {
            return []
        }

        let position = synchronizer.position()
        let startIndex: Int
        if settings.automaticSyncEnabled {
            startIndex = document.anticipatedLineIndex(
                at: position,
                enabled: true
            ) ?? 0
        } else {
            startIndex = document.lineIndex(
                at: position,
                offset: settings.lyricOffset
            ) ?? 0
        }
        let endIndex = min(document.lines.count, startIndex + max(1, limit))
        return document.lines[startIndex..<endIndex].map(\.displayText)
    }
}
