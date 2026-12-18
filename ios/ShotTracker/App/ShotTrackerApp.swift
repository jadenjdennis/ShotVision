import SwiftData
import SwiftUI

@main
struct ShotTrackerApp: App {
    var body: some Scene {
        WindowGroup { RootView() }
            .modelContainer(for: SessionRecord.self)
    }
}
