import Foundation

enum LyricsClientError: LocalizedError, Equatable {
    case invalidResponse
    case server(Int)
    case network

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "歌词服务返回了无法识别的数据"
        case .server(let code):
            return "歌词服务暂时不可用（\(code)）"
        case .network:
            return "无法连接歌词服务"
        }
    }
}

protocol LyricsProviding {
    func lyrics(for track: TrackInfo, forceRefresh: Bool) async throws -> LyricsResult
}

final class LRCLIBClient {
    private struct Response: Decodable {
        let id: Int?
        let trackName: String
        let artistName: String
        let albumName: String?
        let duration: TimeInterval?
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?
    }

    private let session: URLSession
    private let baseURL: URL
    private let parser: LRCParser
    private let plainLyricsBuilder: PlainLyricsBuilder

    init(
        session: URLSession = .shared,
        baseURL: URL = URL(string: "https://lrclib.net")!,
        parser: LRCParser = LRCParser(),
        plainLyricsBuilder: PlainLyricsBuilder = PlainLyricsBuilder()
    ) {
        self.session = session
        self.baseURL = baseURL
        self.parser = parser
        self.plainLyricsBuilder = plainLyricsBuilder
    }

    func fetch(track: TrackInfo) async throws -> LyricDocument? {
        if let exact = try await exactMatch(track: track),
           let document = makeDocument(from: exact, track: track) {
            return document
        }

        let fieldCandidates = try await search(queryItems: [
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "artist_name", value: track.artist)
        ])
        if let best = bestCandidate(in: fieldCandidates, for: track),
           let document = makeDocument(from: best, track: track) {
            return document
        }

        try? await Task.sleep(nanoseconds: 250_000_000)
        let keyword = "\(cleanedTitle(track.title)) \(track.artist)"
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let keywordCandidates = try await search(queryItems: [
            URLQueryItem(name: "q", value: keyword)
        ])
        guard let best = bestCandidate(in: keywordCandidates, for: track) else {
            return nil
        }
        return makeDocument(from: best, track: track)
    }

    private func exactMatch(track: TrackInfo) async throws -> Response? {
        var components = URLComponents(
            url: baseURL.appendingPathComponent("api/get"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "artist_name", value: track.artist),
            URLQueryItem(name: "album_name", value: track.album),
            URLQueryItem(name: "duration", value: String(Int(track.duration.rounded())))
        ]

        let (data, response) = try await perform(components.url!)
        if response.statusCode == 404 {
            return nil
        }
        guard (200..<300).contains(response.statusCode) else {
            throw LyricsClientError.server(response.statusCode)
        }
        return try decode(Response.self, from: data)
    }

    private func search(queryItems: [URLQueryItem]) async throws -> [Response] {
        var components = URLComponents(
            url: baseURL.appendingPathComponent("api/search"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = queryItems

        let (data, response) = try await perform(components.url!)
        guard (200..<300).contains(response.statusCode) else {
            throw LyricsClientError.server(response.statusCode)
        }
        return try decode([Response].self, from: data)
    }

    private func perform(_ url: URL) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("LyricFloat/1.9 (personal macOS client)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw LyricsClientError.invalidResponse
            }
            return (data, http)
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

    private func makeDocument(from response: Response, track: TrackInfo) -> LyricDocument? {
        guard response.instrumental != true else { return nil }

        if let synced = response.syncedLyrics,
           !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let parsed = try? parser.parse(
               synced,
               trackKey: track.lookupKey,
               source: .lrclib
           ) {
            return LyricDocument(
                trackKey: parsed.trackKey,
                source: parsed.source,
                lines: parsed.lines,
                plainLyrics: response.plainLyrics
            )
        }

        guard let plain = response.plainLyrics else { return nil }
        return plainLyricsBuilder.build(
            plain,
            trackKey: track.lookupKey,
            source: .lrclib,
            duration: track.duration
        )
    }

    private func bestCandidate(in responses: [Response], for track: TrackInfo) -> Response? {
        responses
            .filter(hasLyrics)
            .min { score($0, for: track) < score($1, for: track) }
    }

    private func hasLyrics(_ response: Response) -> Bool {
        guard response.instrumental != true else { return false }
        let synced = response.syncedLyrics?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let plain = response.plainLyrics?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return !synced.isEmpty || !plain.isEmpty
    }

    private func score(_ response: Response, for track: TrackInfo) -> Double {
        var value = abs((response.duration ?? track.duration) - track.duration)
        if cleanedTitle(response.trackName).localizedCaseInsensitiveCompare(
            cleanedTitle(track.title)
        ) != .orderedSame {
            value += 30
        }
        if response.artistName.localizedCaseInsensitiveCompare(track.artist) != .orderedSame {
            value += 30
        }
        if let album = response.albumName,
           !track.album.isEmpty,
           album.localizedCaseInsensitiveCompare(track.album) != .orderedSame {
            value += 5
        }
        return value
    }

    private func cleanedTitle(_ title: String) -> String {
        title
            .replacingOccurrences(
                of: #"\s*[\(\[\{（【].*?[\)\]\}）】]\s*"#,
                with: " ",
                options: .regularExpression
            )
            .replacingOccurrences(
                of: #"(?i)\s+(feat\.?|ft\.?)\s+.*$"#,
                with: "",
                options: .regularExpression
            )
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
