import Darwin
import Foundation
import NaturalLanguage

private final class TestContext {
    private(set) var passed = 0
    private(set) var failed = 0

    func expect(_ condition: @autoclosure () -> Bool, _ name: String) {
        if condition() {
            passed += 1
            print("✓ \(name)")
        } else {
            failed += 1
            print("✗ \(name)")
        }
    }
}

@main
struct SelfTestMain {
    static func main() async {
        let tests = TestContext()
        testLRCParser(tests)
        testLanguageDetection(tests)
        testSynchronizer(tests)
        testLineStabilizer(tests)
        testWindowBoundary(tests)
        await testCache(tests)
        await testLRCLIBClient(tests)
        await testNeteaseClient(tests)

        print("\n\(tests.passed) passed, \(tests.failed) failed")
        if tests.failed > 0 {
            exit(1)
        }
    }

    private static func testLineStabilizer(_ tests: TestContext) {
        var stabilizer = LineDisplayStabilizer()
        tests.expect(
            stabilizer.resolve(desiredIndex: 4, at: 20) == 4,
            "Line stabilizer accepts the current line"
        )
        tests.expect(
            stabilizer.resolve(desiredIndex: 3, at: 19.85) == 4,
            "Small player jitter cannot move lyrics backwards"
        )
        tests.expect(
            stabilizer.resolve(desiredIndex: 1, at: 15) == 1,
            "A real backwards seek updates lyrics immediately"
        )
        tests.expect(
            stabilizer.resolve(desiredIndex: 7, at: 35) == 7,
            "A forward seek updates lyrics immediately"
        )
    }

    private static func testLanguageDetection(_ tests: TestContext) {
        let english = LyricLanguageDetector.detect(
            texts: ["When the night has come", "And the land is dark"]
        )
        tests.expect(english?.identifier == NLLanguage.english.rawValue, "Detects a reliable lyric language")
        tests.expect(
            LyricLanguageDetector.detect(texts: ["Oh", "♪"]) == nil,
            "Ambiguous short lyrics are skipped silently"
        )
        tests.expect(
            LyricLanguageDetector.detect(texts: ["123", "♪ ..."]) == nil,
            "Non-language lyrics are skipped silently"
        )
        tests.expect(
            LyricLanguageDetector.containsTranslatableText("你好，世界") == false,
            "Chinese lyrics remain untranslated"
        )
    }

    private static func testLRCParser(_ tests: TestContext) {
        let content = """
        [offset:250]
        [00:01.5][00:03.50]First line
        [00:03.500]第一行
        [01:02.125]Last line
        """
        do {
            let document = try LRCParser().parse(content, trackKey: "track", source: .local)
            tests.expect(document.lines.count == 3, "LRC parses multiple timestamps")
            tests.expect(abs(document.lines[0].timestamp - 1.75) < 0.001, "LRC applies offset")
            tests.expect(document.lines[1].texts == ["First line", "第一行"], "LRC groups bilingual lines")
            tests.expect(document.lineIndex(at: 4) == 1, "LRC finds active line")
            tests.expect(
                document.anticipatedLineIndex(
                    at: 3.60,
                    enabled: true
                ) == 0,
                "Calibrated timing keeps the current line before transition"
            )
            tests.expect(
                document.anticipatedLineIndex(
                    at: 3.64,
                    enabled: true
                ) == 1,
                "Calibrated timing changes line after transition"
            )
            tests.expect(
                document.anticipatedLineIndex(
                    at: 10,
                    enabled: true
                ) == 1,
                "Automatic timing does not skip during a long gap"
            )
            tests.expect(
                document.anticipatedLineIndex(at: 90, enabled: true) == 2,
                "Adaptive timing remains inside the document"
            )
            tests.expect(document.lineIndex(at: 0.5) == nil, "LRC handles prelude")
            tests.expect(
                document.lineIndex(at: 3.5, offset: 0.35) == 1,
                "LRC applies display timing offset"
            )
        } catch {
            tests.expect(false, "LRC parses valid input: \(error)")
        }

        do {
            _ = try LRCParser().parse("plain text", trackKey: "x", source: .local)
            tests.expect(false, "LRC rejects untimed text")
        } catch {
            tests.expect(error as? LRCParserError == .noTimedLines, "LRC rejects untimed text")
        }

        let estimated = PlainLyricsBuilder().build(
            "Line one\nLine two\nLine three",
            trackKey: "plain",
            source: .appleMusic,
            duration: 90
        )
        tests.expect(estimated?.lines.count == 3, "Plain lyrics generate estimated timing")
        tests.expect(
            (estimated?.lines[1].timestamp ?? 0) > (estimated?.lines[0].timestamp ?? 0),
            "Estimated timing advances line by line"
        )
    }

    private static func testSynchronizer(_ tests: TestContext) {
        let track = TrackInfo(
            persistentID: "id",
            title: "Song",
            artist: "Artist",
            album: "Album",
            duration: 120
        )
        var synchronizer = PlaybackSynchronizer()
        synchronizer.update(
            PlaybackSnapshot(state: .playing, track: track, position: 10),
            at: 100
        )
        tests.expect(
            abs(synchronizer.position(at: 102.5) - 12.5) < 0.001,
            "Playback interpolates while playing"
        )

        synchronizer.update(
            PlaybackSnapshot(state: .playing, track: track, position: 10.8),
            at: 101
        )
        tests.expect(
            abs(synchronizer.position(at: 102) - 11.956) < 0.001,
            "Playback smooths small Apple Music sampling jitter"
        )
        tests.expect(
            synchronizer.lastUpdateWasDiscontinuity == false,
            "Small sampling jitter is not treated as a seek"
        )

        synchronizer.update(
            PlaybackSnapshot(state: .playing, track: track, position: 40),
            at: 103
        )
        tests.expect(
            abs(synchronizer.position(at: 103) - 40) < 0.001,
            "Playback applies a real seek immediately"
        )
        tests.expect(
            synchronizer.lastUpdateWasDiscontinuity,
            "A real seek is marked as a discontinuity"
        )

        synchronizer.update(
            PlaybackSnapshot(state: .paused, track: track, position: 42),
            at: 110
        )
        tests.expect(
            abs(synchronizer.position(at: 150) - 42) < 0.001,
            "Playback freezes while paused"
        )

        synchronizer.update(
            PlaybackSnapshot(state: .playing, track: track, position: 119),
            at: 200
        )
        tests.expect(
            abs(synchronizer.position(at: 210) - 120) < 0.001,
            "Playback caps at duration"
        )
    }

    private static func testWindowBoundary(_ tests: TestContext) {
        let dockVisible = CGRect(x: 0, y: 80, width: 1_440, height: 780)
        let constrained = WindowFrameConstraint.constrain(
            CGRect(x: -40, y: 0, width: 720, height: 118),
            to: dockVisible,
            minimumSize: CGSize(width: 430, height: 96)
        )
        tests.expect(constrained.minX == 0, "Window stays inside horizontal screen edge")
        tests.expect(constrained.minY == 80, "Window stays above a visible Dock")

        let noBottomDock = CGRect(x: 0, y: 0, width: 1_440, height: 860)
        let bottom = WindowFrameConstraint.constrain(
            CGRect(x: 100, y: -30, width: 720, height: 118),
            to: noBottomDock,
            minimumSize: CGSize(width: 430, height: 96)
        )
        tests.expect(bottom.minY == 0, "Window reaches bottom when no Dock occupies it")
    }

    private static func testCache(_ tests: TestContext) async {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let cache = LyricsCache(directory: directory)
        let track = sampleTrack
        let document = LyricDocument(
            trackKey: track.lookupKey,
            source: .lrclib,
            lines: [TimedLyricLine(timestamp: 1, texts: ["Hello"])],
            plainLyrics: "Hello"
        )

        do {
            try await cache.save(document, for: track)
            let loaded = await cache.load(for: track)
            tests.expect(loaded?.source == .cache, "Cache marks online lyrics as cached")
            tests.expect(loaded?.lines == document.lines, "Cache preserves timed lines")
        } catch {
            tests.expect(false, "Cache round trip: \(error)")
        }
    }

    private static func testLRCLIBClient(_ tests: TestContext) async {
        URLProtocolMock.requestHandler = { request in
            guard let url = request.url else { throw URLError(.badURL) }
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            tests.expect(components?.path == "/api/get", "LRCLIB uses exact endpoint")
            let query = Dictionary(
                uniqueKeysWithValues: (components?.queryItems ?? []).map { ($0.name, $0.value ?? "") }
            )
            tests.expect(query["track_name"] == "你好 World", "LRCLIB URL-encodes track metadata")

            let body = """
            {
              "id": 1,
              "trackName": "你好 World",
              "artistName": "Test Artist",
              "albumName": "Album",
              "duration": 180,
              "instrumental": false,
              "plainLyrics": "Hello",
              "syncedLyrics": "[00:01.00]Hello"
            }
            """.data(using: .utf8)!
            return (200, body)
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolMock.self]
        let client = LRCLIBClient(
            session: URLSession(configuration: configuration),
            baseURL: URL(string: "https://example.test")!
        )

        do {
            let document = try await client.fetch(track: sampleTrack)
            tests.expect(document?.lines.first?.displayText == "Hello", "LRCLIB parses synced lyrics")
            tests.expect(document?.source == .lrclib, "LRCLIB marks its provider source")
        } catch {
            tests.expect(false, "LRCLIB exact lookup: \(error)")
        }

        URLProtocolMock.requestHandler = { request in
            guard let url = request.url,
                  let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                throw URLError(.badURL)
            }
            if components.path == "/api/get" {
                return (404, Data())
            }
            let query = Dictionary(
                uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") }
            )
            if query["q"] == nil {
                return (200, "[]".data(using: .utf8)!)
            }
            tests.expect(query["q"]?.contains("你好 World") == true, "LRCLIB retries keyword search")
            let body = """
            [{
              "id": 2,
              "trackName": "你好 World",
              "artistName": "Test Artist",
              "albumName": "Album",
              "duration": 180,
              "instrumental": false,
              "plainLyrics": "First plain line\\nSecond plain line",
              "syncedLyrics": null
            }]
            """.data(using: .utf8)!
            return (200, body)
        }

        do {
            let plainDocument = try await client.fetch(track: sampleTrack)
            tests.expect(plainDocument?.lines.count == 2, "LRCLIB uses plain lyrics as timed fallback")
        } catch {
            tests.expect(false, "LRCLIB keyword/plain fallback: \(error)")
        }
        URLProtocolMock.requestHandler = nil
    }

    private static func testNeteaseClient(_ tests: TestContext) async {
        URLProtocolMock.requestHandler = { request in
            guard let url = request.url,
                  let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                throw URLError(.badURL)
            }

            if components.path == "/api/search/get/web" {
                let query = Dictionary(
                    uniqueKeysWithValues: (components.queryItems ?? []).map {
                        ($0.name, $0.value ?? "")
                    }
                )
                tests.expect(
                    query["s"] == "你好 World Test Artist",
                    "Backup provider sends only searchable track metadata"
                )
                return (200, """
                {
                  "result": {
                    "songs": [{
                      "id": 42,
                      "name": "你好 World",
                      "duration": 180200,
                      "artists": [{"name": "Test Artist"}],
                      "album": {"name": "Album"}
                    }]
                  }
                }
                """.data(using: .utf8)!)
            }

            tests.expect(components.path == "/api/song/lyric", "Backup provider requests timed lyrics")
            return (200, """
            {
              "lrc": {
                "lyric": "[00:01.00]作词 : Someone\\n[00:10.00]Hello\\n[00:15.00]World"
              },
              "tlyric": {
                "lyric": "[00:10.00]你好\\n[00:15.00]世界"
              }
            }
            """.data(using: .utf8)!)
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolMock.self]
        let client = NeteaseLyricsClient(
            session: URLSession(configuration: configuration),
            baseURL: URL(string: "https://example.test")!
        )

        do {
            let document = try await client.fetch(track: sampleTrack)
            tests.expect(document?.source == .netease, "Backup lyrics record its provider")
            tests.expect(document?.lines.count == 2, "Backup lyrics remove metadata credit lines")
            tests.expect(
                document?.translations?["Hello"] == "你好",
                "Provider translation is paired without delaying source lyrics"
            )
        } catch {
            tests.expect(false, "Backup lyrics lookup: \(error)")
        }
        URLProtocolMock.requestHandler = nil
    }

    private static var sampleTrack: TrackInfo {
        TrackInfo(
            persistentID: "id",
            title: "你好 World",
            artist: "Test Artist",
            album: "Album",
            duration: 180
        )
    }
}

private final class URLProtocolMock: URLProtocol {
    static var requestHandler: ((URLRequest) throws -> (Int, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.requestHandler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (status, data) = try handler(request)
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: status,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
