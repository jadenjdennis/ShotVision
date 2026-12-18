import SwiftData
import SwiftUI

@main
struct ShotTrackerApp: App {
    var body: some Scene {
        WindowGroup { HistoryView() }
            .modelContainer(for: SessionRecord.self)
    }
}
