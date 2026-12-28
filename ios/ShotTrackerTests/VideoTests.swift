import XCTest
@testable import ShotTracker

final class VideoTests: XCTestCase {
    /// Answers every request with a set reply, so no test touches the network.
    private final class Stub: URLProtocol {
        nonisolated(unsafe) static var status = 200
        nonisolated(unsafe) static var body = Data()
        nonisolated(unsafe) static var requests: [URLRequest] = []
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            Self.requests.append(request)
            let reply = HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: reply, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Self.body)
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    private func library(key: String? = "test", status: Int = 200) -> VideoLibrary {
        let name = "VideoTests"
        UserDefaults().removePersistentDomain(forName: name)
        Stub.requests = []
        Stub.status = status
        Stub.body = Data(#"{"items":[{"id":{"videoId":"abc"},"snippet":{"title":"Klay&#39;s form","channelTitle":"NBA"}}]}"#.utf8)
        let settings = URLSessionConfiguration.ephemeral
        settings.protocolClasses = [Stub.self]
        return VideoLibrary(key: key, session: URLSession(configuration: settings), store: UserDefaults(suiteName: name)!)
    }

    func testEveryTopicHasChosenVideos() {
        for topic in VideoTopic.allCases { XCTAssertFalse(VideoLibrary.chosen(topic).isEmpty, topic.rawValue) }
    }

    func testSearchIsUsedThenRemembered() async {
        let library = library()
        let first = await library.picks(for: .threes), second = await library.picks(for: .threes)
        XCTAssertEqual(first, .init(videos: [Video(id: "abc", title: "Klay's form", channel: "NBA")], live: true))
        XCTAssertEqual(first, second)
        XCTAssertEqual(Stub.requests.count, 1)
    }

    func testOnlyTheTopicIsSent() async throws {
        _ = await library().picks(for: .threes)
        let url = try XCTUnwrap(Stub.requests.first?.url)
        let sent = Set(URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!.map(\.name))
        XCTAssertEqual(sent, ["part", "type", "videoEmbeddable", "safeSearch", "relevanceLanguage", "maxResults", "q"])
        XCTAssertTrue(url.absoluteString.contains("NBA%20player%20teaches%20three%20point%20shooting"))
    }

    func testOutOfQuotaFallsBackAndStopsAsking() async {
        let library = library(status: 403)
        for _ in 0..<3 {
            let picks = await library.picks(for: .layups)
            XCTAssertEqual(picks, .init(videos: VideoLibrary.chosen(.layups), live: false))
        }
        XCTAssertEqual(Stub.requests.count, 1)
    }

    func testNoKeyNeverSearches() async {
        let picks = await library(key: nil).picks(for: .form)
        XCTAssertFalse(picks.live)
        XCTAssertTrue(Stub.requests.isEmpty)
    }
}
