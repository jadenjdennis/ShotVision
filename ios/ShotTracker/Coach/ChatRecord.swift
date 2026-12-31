import Foundation
import SwiftData

/// One saved conversation with the coach. Stored only on this phone.
@Model
final class ChatRecord {
    var updated = Date()
    var title = ""
    /// `[CoachMessage]` as JSON, in order.
    var saved = Data()

    init(_ messages: [CoachMessage]) { update(messages) }

    var messages: [CoachMessage] { (try? JSONDecoder().decode([CoachMessage].self, from: saved)) ?? [] }

    func update(_ messages: [CoachMessage]) {
        updated = Date()
        title = Self.title(messages)
        saved = (try? JSONEncoder().encode(messages)) ?? saved
    }

    /// The first thing the player asked.
    static func title(_ messages: [CoachMessage]) -> String {
        let first = messages.first(where: \.mine)?.text ?? ""
        return first.count > 60 ? first.prefix(60).trimmingCharacters(in: .whitespaces) + "…" : first
    }
}

/// Saves the open conversation as it grows. A chat exists once the player has said something.
@MainActor
final class ChatKeeper {
    private let context: ModelContext
    private(set) var chat: ChatRecord?

    init(_ context: ModelContext) { self.context = context }

    func open(_ chat: ChatRecord?) { self.chat = chat }

    func save(_ messages: [CoachMessage]) {
        guard messages.contains(where: \.mine) else { return }
        if let chat, chat.modelContext != nil {
            chat.update(messages)
        } else {
            let made = ChatRecord(messages)
            context.insert(made)
            chat = made
        }
        try? context.save()
    }
}
