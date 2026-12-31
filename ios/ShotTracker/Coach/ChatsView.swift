import SwiftData
import SwiftUI

/// Earlier conversations, newest first.
struct ChatsView: View {
    let onOpen: (ChatRecord) -> Void
    let onDelete: (ChatRecord) -> Void

    @Environment(\.modelContext) private var context
    @Query(sort: \ChatRecord.updated, order: .reverse) private var chats: [ChatRecord]
    @State private var search = ""
    @State private var clearing = false

    private var shown: [ChatRecord] {
        search.isEmpty ? chats : chats.filter { chat in
            chat.messages.contains { $0.text.localizedCaseInsensitiveContains(search) }
        }
    }

    var body: some View {
        List {
            ForEach(shown) { chat in
                Button { onOpen(chat) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(chat.title).font(.headline).lineLimit(2)
                        Text(chat.updated, format: .dateTime.month().day().hour().minute())
                            .font(.subheadline).foregroundStyle(Theme.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            .onDelete { rows in rows.map { shown[$0] }.forEach(delete) }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.ground.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
        .searchable(text: $search, prompt: "Search chats")
        .overlay {
            if chats.isEmpty {
                ContentUnavailableView("No chats yet", systemImage: "bubble.left.and.bubble.right",
                                       description: Text("What you ask the coach is kept here, on this phone only."))
            } else if shown.isEmpty {
                ContentUnavailableView.search(text: search)
            }
        }
        .navigationTitle("Chats")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !chats.isEmpty {
                Button("Delete all", role: .destructive) { clearing = true }.tint(Theme.miss)
            }
        }
        .confirmationDialog("Delete all chats?", isPresented: $clearing, titleVisibility: .visible) {
            Button("Delete all chats", role: .destructive) { chats.forEach(delete) }
        } message: {
            Text("This deletes every conversation with the coach from this phone. It can\u{2019}t be undone.")
        }
    }

    private func delete(_ chat: ChatRecord) {
        onDelete(chat)
        context.delete(chat)
        try? context.save()
    }
}
