import Foundation

final class NeteaseLyricsClient {
    private struct SearchEnvelope: Decodable {
        let result: SearchResult?
    }

    private struct SearchResult: Decodable {
        let songs: [Song]?
    }

    private struct Song: Decodable {
        struct Artist: Decodable {
            let name: String
        }

        struct Album: Decodable {
            let name: String
        }

        let id: Int
        let name: String
        let duration: TimeInterval
        let artists: [Artist]
        let album: Album
    }

    private struct LyricsEnvelope: Decodable {
        struct Payload: Decodable {
            let lyric: String?
        }

        let lrc: Payload?
        let tlyric: Payload?
    }

    private let session: URLSession
    private let baseURL: URL
    private let parser: LRCParser

    init(
        session: URLSession = .shared,
        baseURL: URL = URL(string: "https://music.163.com")!,
        parser: LRCParser = LRCParser()
    ) {
        self.session = session
        self.baseURL = baseURL
        self.parser = parser
    }

    func fetch(track: TrackInfo) async throws -> LyricDocument? {
        let candidates = try await search(track: track)
        guard let song = bestCandidate(in: candidates, for: track) else {
            return nil
        }

        let response = try await lyrics(songID: song.id)
        guard let content = response.lrc?.lyric,
              !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let parsed = try? parser.parse(
                  content,
                  trackKey: track.lookupKey,
                  source: .netease
              ) else {
            return nil
        }

        let lines = parsed.lines.filter { !isCreditLine($0) }
        guard !lines.isEmpty else { return nil }

        var translations: [String: String] = [:]
        if let translatedContent = response.tlyric?.lyric,
           let translated = try? parser.parse(
               translatedContent,
               trackKey: track.lookupKey,
               source: .netease
           ) {
            for line in lines {
                guard let nearest = translated.lines.min(by: {
                    abs($0.timestamp - line.timestamp) < abs($1.timestamp - line.timestamp)
                }), abs(nearest.timestamp - line.timestamp) <= 0.25 else {
                    continue
                }
                translations[line.displayText] = nearest.displayText
            }
        }

        return LyricDocument(
            trackKey: track.lookupKey,
            source: .netease,
            lines: lines,
            plainLyrics: lines.map(\.displayText).joined(separator: "\n"),
            translations: translations.isEmpty ? nil : translations
        )
    }

    private func search(track: TrackInfo) async throws -> [Song] {
        var components = URLComponents(
            url: baseURL.appendingPathComponent("api/search/get/web"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "s", value: "\(track.title) \(track.artist)"),
            URLQueryItem(name: "type", value: "1"),
            URLQueryItem(name: "offset", value: "0"),
            URLQueryItem(name: "total", value: "true"),
            URLQueryItem(name: "limit", value: "10")
        ]
        let data = try await perform(components.url!)
        return try decode(SearchEnvelope.self, from: data).result?.songs ?? []
    }

    private func lyrics(songID: Int) async throws -> LyricsEnvelope {
        var components = URLComponents(
            url: baseURL.appendingPathComponent("api/song/lyric"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "id", value: String(songID)),
            URLQueryItem(name: "lv", value: "1"),
            URLQueryItem(name: "kv", value: "1"),
            URLQueryItem(name: "tv", value: "-1")
        ]
        let data = try await perform(components.url!)
        return try decode(LyricsEnvelope.self, from: data)
    }

    private func perform(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue(
            "LyricFloat/2.0 (personal macOS client)",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw LyricsClientError.invalidResponse
            }
            guard (200..<300).contains(http.statusCode) else {
                throw LyricsClientError.server(http.statusCode)
            }
            return data
        } catch let error as LyricsClientError {
            throw error
        } catch {
            throw LyricsClientError.network
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw LyricsClientError.invalidResponse
        }
    }

    private func bestCandidate(in songs: [Song], for track: TrackInfo) -> Song? {
        songs
            .filter { song in
                normalized(song.name) == normalized(track.title)
                    && song.artists.contains {
                        normalized($0.name) == normalized(track.artist)
                    }
                    && abs(song.duration / 1_000 - track.duration) <= 3
            }
            .min { score($0, for: track) < score($1, for: track) }
    }

    private func score(_ song: Song, for track: TrackInfo) -> Double {
        var value = abs(song.duration / 1_000 - track.duration)
        if !track.album.isEmpty, normalized(song.album.name) != normalized(track.album) {
            value += 1
        }
        return value
    }

    private func normalized(_ value: String) -> String {
        value
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .replacingOccurrences(
                of: #"\s*[\(\[\{（【].*?[\)\]\}）】]\s*"#,
                with: " ",
                options: .regularExpression
            )
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private func isCreditLine(_ line: TimedLyricLine) -> Bool {
        guard line.timestamp <= 5 else { return false }
        let text = line.displayText.lowercased()
        return text.contains("作词")
            || text.contains("作曲")
            || text.contains("编曲")
            || text.contains("lyricist")
            || text.contains("composer")
    }
}
