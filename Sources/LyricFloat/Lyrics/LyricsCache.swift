import Foundation

actor LyricsCache {
    private let directory: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first!
            .appendingPathComponent("LyricFloat", isDirectory: true)
            .appendingPathComponent("Lyrics", isDirectory: true)
        self.directory = base
        self.encoder = JSONEncoder()
        self.decoder = JSONDecoder()
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    func load(for track: TrackInfo) -> LyricDocument? {
        let url = fileURL(for: track)
        guard
            let data = try? Data(contentsOf: url),
            var document = try? decoder.decode(LyricDocument.self, from: data)
        else {
            return nil
        }
        // Version 1.x used a provider-agnostic `.online` value. Those cached
        // timelines cannot be quality-ranked and must be refreshed once.
        if document.source == .online {
            return nil
        }
        if document.source == .lrclib || document.source == .netease {
            document.source = .cache
        }
        return document
    }

    func save(_ document: LyricDocument, for track: TrackInfo) throws {
        let data = try encoder.encode(document)
        try data.write(to: fileURL(for: track), options: .atomic)
    }

    func remove(for track: TrackInfo) throws {
        let url = fileURL(for: track)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    private func fileURL(for track: TrackInfo) -> URL {
        directory.appendingPathComponent("\(Self.fnv1a(track.lookupKey)).json")
    }

    private static func fnv1a(_ value: String) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in value.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return String(hash, radix: 16)
    }
}
