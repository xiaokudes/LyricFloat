import SwiftUI
import Translation

@available(macOS 15.0, *)
struct TranslationDriverView: View {
    @EnvironmentObject private var model: AppModel

    @State private var configuration: TranslationSession.Configuration?
    @State private var activeSourceIdentifier: String?
    @State private var lastReliableSourceIdentifier: String?
    @State private var triggerTask: Task<Void, Never>?
    @State private var isTranslationRunning = false
    @State private var needsRefreshAfterCurrentBatch = false

    var body: some View {
        Color.clear
        .frame(width: 1, height: 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .translationTask(configuration) { session in
            await translateVisibleLines(using: session)
        }
        .onAppear {
            scheduleTranslation()
        }
        .onChange(of: model.currentLine) { _ in
            scheduleTranslation()
        }
        .onChange(of: model.nextLine) { _ in
            scheduleTranslation()
        }
        .onChange(of: model.currentTrack?.lookupKey) { _ in
            triggerTask?.cancel()
            configuration = nil
            activeSourceIdentifier = nil
            lastReliableSourceIdentifier = nil
            isTranslationRunning = false
            needsRefreshAfterCurrentBatch = false
            model.resetTranslationCache()
            scheduleTranslation()
        }
        .onDisappear {
            triggerTask?.cancel()
        }
    }

    private func scheduleTranslation() {
        triggerTask?.cancel()
        triggerTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard !Task.isCancelled else { return }
            requestTranslation()
        }
    }

    private func requestTranslation() {
        guard model.status == .ready else { return }
        guard !isTranslationRunning else {
            needsRefreshAfterCurrentBatch = true
            return
        }

        let detection = LyricLanguageDetector.detect(
            texts: Array(model.translationCandidates().prefix(6))
        )
        if let detection {
            guard !detection.isChinese else {
                activeSourceIdentifier = nil
                configuration = nil
                return
            }
            lastReliableSourceIdentifier = detection.identifier
        }

        // Short lyric fragments inherit a language only after this track has
        // produced a reliable sample. An unknown language is silently skipped.
        guard let sourceIdentifier = detection?.identifier
                ?? lastReliableSourceIdentifier,
              !pendingLines.isEmpty else {
            return
        }

        if configuration == nil || activeSourceIdentifier != sourceIdentifier {
            activeSourceIdentifier = sourceIdentifier
            configuration = TranslationSession.Configuration(
                source: Locale.Language(identifier: sourceIdentifier),
                target: Locale.Language(identifier: "zh-Hans")
            )
        } else {
            configuration?.invalidate()
        }
    }

    @MainActor
    private func translateVisibleLines(using session: TranslationSession) async {
        let lines = pendingLines
        guard model.status == .ready,
              let sourceIdentifier = activeSourceIdentifier,
              !lines.isEmpty else {
            return
        }

        isTranslationRunning = true
        needsRefreshAfterCurrentBatch = false
        let trackKey = model.currentTrack?.lookupKey
        defer {
            isTranslationRunning = false
            if needsRefreshAfterCurrentBatch {
                needsRefreshAfterCurrentBatch = false
                scheduleTranslation()
            }
        }

        let source = Locale.Language(identifier: sourceIdentifier)
        let target = Locale.Language(identifier: "zh-Hans")
        let availability = await LanguageAvailability().status(
            from: source,
            to: target
        )
        guard availability != .unsupported else { return }

        do {
            let requests = lines.map {
                TranslationSession.Request(sourceText: $0)
            }
            let responses = try await session.translations(from: requests)
            guard model.currentTrack?.lookupKey == trackKey else { return }
            for response in responses
            where !response.targetText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                model.storeTranslation(response.targetText, for: response.sourceText)
            }
        } catch {
            // Original lyrics remain live when translation is unavailable or
            // the language model download is declined.
        }
    }

    private var pendingLines: [String] {
        var seen = Set<String>()
        return model.translationCandidates(limit: 12).filter { text in
            guard LyricLanguageDetector.containsTranslatableText(text),
                  model.translation(for: text) == nil,
                  !seen.contains(text) else {
                return false
            }
            seen.insert(text)
            return true
        }
    }
}
