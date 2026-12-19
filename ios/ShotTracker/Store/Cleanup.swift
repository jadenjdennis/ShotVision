import Foundation
import SwiftData

@MainActor
enum Cleanup {
    /// Removes sessions in which no shot was detected. Their videos stay on the phone, in
    /// case detection missed real shots.
    static func removeEmptySessions(_ context: ModelContext) {
        let sessions = (try? context.fetch(FetchDescriptor<SessionRecord>())) ?? []
        for session in sessions where session.shots.isEmpty {
            context.delete(session)
        }
        try? context.save()
    }

    /// Removes every session, and every session file (videos included) in `folder`.
    static func removeAll(_ context: ModelContext, folder: URL = SessionFiles.folder) {
        let sessions = (try? context.fetch(FetchDescriptor<SessionRecord>())) ?? []
        sessions.forEach(context.delete)
        try? context.save()
        let files = (try? FileManager.default.contentsOfDirectory(at: folder,
                                                                  includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix("session_") {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
