import Foundation

/// What a video is about. The search text here is the only thing ever sent to YouTube's
/// search: never stats, names or anything said to the coach.
enum VideoTopic: String, CaseIterable, Codable, Identifiable {
    case form, threes, midrange, layups, quick, stamina

    var id: String { rawValue }
    var title: String {
        switch self {
        case .form: "Shooting form"
        case .threes: "Threes"
        case .midrange: "Midrange"
        case .layups: "Layups"
        case .quick: "Quick release"
        case .stamina: "Shooting tired"
        }
    }
    var search: String {
        switch self {
        case .form: "NBA player teaches shooting form"
        case .threes: "NBA player teaches three point shooting"
        case .midrange: "NBA player teaches midrange jumper"
        case .layups: "NBA player teaches finishing layups"
        case .quick: "NBA player teaches catch and shoot footwork"
        case .stamina: "NBA player shooting workout conditioning"
        }
    }
}

extension Pattern {
    var topic: VideoTopic {
        switch kind {
        case .late: .stamina
        case .quick: .quick
        case .change: .form
        case .spot, .balance:
            switch zone {
            case .three: .threes
            case .midrange: .midrange
            case .layup: .layups
            default: .form
            }
        }
    }
}

struct Video: Codable, Identifiable, Equatable {
    let id, title, channel: String
    var thumbnail: URL? { URL(string: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg") }
}

/// Live search when it can, the list chosen in advance when it cannot.
actor VideoLibrary {
    static let shared = VideoLibrary()

    struct Picks: Equatable {
        let videos: [Video]
        let live: Bool
    }
    private struct Saved: Codable { let date: Date; let videos: [Video] }
    private struct Bundled: Decodable { let id, title, channel: String; let topics: [VideoTopic] }

    private let key: String?
    private let session: URLSession
    private let store: UserDefaults
    /// One search costs 1% of the free daily quota, so results are kept for a week.
    private let freshness = 7 * 86_400.0

    init(key: String? = VideoLibrary.bundledKey(), session: URLSession = .init(configuration: .ephemeral),
         store: UserDefaults = .standard) {
        (self.key, self.session, self.store) = (key, session, store)
    }

    func picks(for topic: VideoTopic, now: Date = .now) async -> Picks {
        let slot = "videos.\(topic.rawValue)"
        let saved = store.data(forKey: slot).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        if let saved, now.timeIntervalSince(saved.date) < freshness { return Picks(videos: saved.videos, live: true) }
        if let key, now >= Date(timeIntervalSince1970: store.double(forKey: "videos.pausedUntil")),
           let found = await search(topic, key: key, now: now), !found.isEmpty {
            store.set(try? JSONEncoder().encode(Saved(date: now, videos: found)), forKey: slot)
            return Picks(videos: found, live: true)
        }
        return Picks(videos: Self.chosen(topic), live: false)
    }

    private func search(_ topic: VideoTopic, key: String, now: Date) async -> [Video]? {
        var url = URLComponents(string: "https://www.googleapis.com/youtube/v3/search")!
        url.queryItems = ["part": "snippet", "type": "video", "videoEmbeddable": "true", "safeSearch": "strict",
                          "relevanceLanguage": "en", "maxResults": "8", "q": topic.search]
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: url.url!, timeoutInterval: 8)
        request.setValue(key, forHTTPHeaderField: "X-Goog-Api-Key")
        guard let (data, response) = try? await session.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return nil }
        if status == 403 || status == 429 {  // out of quota: stop asking until it resets
            store.set(Self.quotaReset(after: now).timeIntervalSince1970, forKey: "videos.pausedUntil")
        }
        return status == 200 ? try? Self.parse(data) : nil
    }

    static func parse(_ data: Data) throws -> [Video] {
        struct Reply: Decodable {
            struct Item: Decodable {
                struct ID: Decodable { let videoId: String? }
                struct Snippet: Decodable { let title, channelTitle: String }
                let id: ID
                let snippet: Snippet
            }
            let items: [Item]
        }
        return try JSONDecoder().decode(Reply.self, from: data).items.compactMap { item in
            item.id.videoId.map { Video(id: $0, title: plain(item.snippet.title), channel: plain(item.snippet.channelTitle)) }
        }
    }

    /// Search titles come with HTML entities in them.
    private static func plain(_ text: String) -> String {
        [("&#39;", "'"), ("&quot;", "\""), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")]
            .reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }

    /// The daily quota resets at midnight Pacific time.
    static func quotaReset(after now: Date) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
    }

    static func chosen(_ topic: VideoTopic) -> [Video] {
        let url = Bundle.main.url(forResource: "videos", withExtension: "json")!
        let all = try! JSONDecoder().decode([Bundled].self, from: Data(contentsOf: url))
        return all.filter { $0.topics.contains(topic) }.map { Video(id: $0.id, title: $0.title, channel: $0.channel) }
    }

    /// From youtube.key, a git-ignored file. Without it the app uses the chosen list.
    static func bundledKey() -> String? {
        guard let url = Bundle.main.url(forResource: "youtube", withExtension: "key"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return key.isEmpty ? nil : key
    }
}
