import SwiftData
import SwiftUI

/// Session list underneath; the first-run guide or the welcome screen on top at launch.
struct RootView: View {
    @AppStorage("hasOnboarded") private var hasOnboarded = false
    @AppStorage("userName") private var name = ""
    @AppStorage(ShootingHand.key) private var hand: ShootingHand?
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @Query private var sessions: [SessionRecord]
    @State private var welcoming = true
    @State private var recording = false

    var body: some View {
        ZStack {
            Theme.ground.ignoresSafeArea()
            if !hasOnboarded {
                OnboardingView {
                    hasOnboarded = true
                    welcoming = false  // they were just welcomed
                }
            } else if hand == nil {
                ShootingHandView { hand = $0 }
            } else {
                HistoryView(recording: $recording, onGuide: { (hasOnboarded, hand) = (false, nil) })
                    .accessibilityHidden(welcoming)
                if welcoming {
                    WelcomeView(name: name.trimmingCharacters(in: .whitespaces), insights: insights,
                                onShoot: { recording = true; welcoming = false },
                                onClose: { withAnimation(.easeOut(duration: 0.25)) { welcoming = false } })
                        .transition(.move(edge: .bottom))
                        .zIndex(1)
                }
            }
        }
        .task { Cleanup.removeEmptySessions(context) }
        .task(id: formWork) { await FormReader.run(formWork, in: context) }
        .preferredColorScheme(.light)
        .tint(Theme.ink)
    }

    private var formWork: FormReader.Work {
        .init(hand: hand, allowed: phase == .active && !recording, sessions: sessions.count)
    }

    private var insights: Insights {
        Insights(sessions.map { session in
            Insights.Session(date: session.date, shots: session.shots.map { ($0.zone, $0.result) })
        })
    }
}
