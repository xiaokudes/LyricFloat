import Foundation

final class LyricsService: LyricsProviding {
    private let neteaseClient: NeteaseLyricsClient
    private let lrclibClient: LRCLIBClient
    private let cache: LyricsCache
    private let parser: LRCParser

    init(
        neteaseClient: NeteaseLyricsClient = NeteaseLyricsClient(),
        lrclibClient: LRCLIBClient = LRCLIBClient(),
        cache: LyricsCache = LyricsCache(),
        parser: LRCParser = LRCParser()
    ) {
        self.neteaseClient = neteaseClient
        self.lrclibClient = lrclibClient
        self.cache = cache
        self.parser = parser
    }

    func lyrics(for track: TrackInfo, forceRefresh: Bool = false) async throws -> LyricsResult {
        if !forceRefresh, let cached = await cache.load(for: track) {
            return .found(cached)
        }

        do {
            let netease = try? await neteaseClient.fetch(track: track)
            let fetched: LyricDocument?
            if let netease {
                fetched = netease
            } else {
                fetched = try await lrclibClient.fetch(track: track)
            }

            guard let fetched else {
                if let cached = await cache.load(for: track) {
                    return .found(cached)
                }
                return .notFound
            }
            try? await cache.save(fetched, for: track)
            return .found(fetched)
        } catch {
            if let cached = await cache.load(for: track) {
                return .found(cached)
            }
            throw error
        }
    }

    func importLRC(contents: String, for track: TrackInfo) async throws -> LyricDocument {
        let document = try parser.parse(contents, trackKey: track.lookupKey, source: .local)
        try await cache.save(document, for: track)
        return document
    }
}
