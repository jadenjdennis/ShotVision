import SwiftData
import SwiftUI

@main
struct ShotTrackerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup { RootView() }
            .modelContainer(for: [SessionRecord.self, ChatRecord.self])
    }
}
