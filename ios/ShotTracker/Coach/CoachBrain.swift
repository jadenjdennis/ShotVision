import Foundation
import FoundationModels

/// Answers open questions. A protocol so tests can stand in for the model.
protocol CoachBrain: Sendable {
    func reply(to question: String, instructions: String, history: [CoachMessage]) async throws -> String
}

/// Apple's model, on the phone. Free, private and offline.
struct OnDeviceBrain: CoachBrain {
    func reply(to question: String, instructions: String, history: [CoachMessage]) async throws -> String {
        func text(_ words: String) -> [Transcript.Segment] { [.text(.init(content: words))] }
        var entries: [Transcript.Entry] = [.instructions(.init(segments: text(instructions), toolDefinitions: []))]
        entries += history.map { message in
            message.mine ? .prompt(.init(segments: text(message.text)))
                : .response(.init(assetIDs: [], segments: text(message.text)))
        }
        // A new session each time: the facts can change, and old turns must be left out as a chat grows.
        let session = LanguageModelSession(transcript: Transcript(entries: entries))
        return try await session.respond(to: question, options: GenerationOptions(maximumResponseTokens: 300)).content
    }

    /// Why open questions cannot be answered now, in words for the player. Nil when they can.
    static var problem: String? {
        let rest = "Until then I can only answer the suggestions below."
        return switch Intelligence.current {
        case .on: nil
        case .off: "To answer your own questions I need Apple Intelligence. Turn it on in Settings, under Apple Intelligence & Siri. \(rest)"
        case .gettingReady: "Your phone is still getting Apple Intelligence ready. Keep it on Wi-Fi and power, then ask again. \(rest)"
        case .unsupported: "This phone can't run the model I need for your own questions. I can only answer the suggestions below."
        }
    }
}

/// Whether Apple Intelligence can be used, and what the setup page says about it. An app
/// cannot turn it on; only the player can, in Settings.
enum Intelligence: CaseIterable {
    case on, off, gettingReady, unsupported

    static var current: Intelligence {
        switch SystemLanguageModel.default.availability {
        case .available: .on
        case .unavailable(.appleIntelligenceNotEnabled): .off
        case .unavailable(.modelNotReady): .gettingReady
        case .unavailable: .unsupported
        }
    }

    var title: String {
        switch self {
        case .on: "Your coach stays on this iPhone"
        case .off: "Turn on Apple Intelligence?"
        case .gettingReady: "Your coach is almost ready"
        case .unsupported: "About your coach"
        }
    }

    var message: String {
        switch self {
        case .on: "Apple Intelligence is on, and the coach uses it to answer your questions. It runs on this iPhone. Your questions, stats and videos never go to the cloud."
        case .off: "The coach needs it to answer your own questions. It runs on this iPhone, so your questions, stats and videos never go to the cloud. Everything else works without it."
        case .gettingReady: "Apple Intelligence is still downloading. Keep your iPhone on Wi-Fi and power. The coach will run on this iPhone, and your questions, stats and videos never go to the cloud."
        case .unsupported: "This iPhone can't run Apple Intelligence, so the coach answers a set of ready-made questions from your stats. Nothing goes to the cloud."
        }
    }

    static let steps = "In Settings, go back to the main list, tap Apple Intelligence & Siri, and switch it on. Then come back here."
}
