import SwiftData
import SwiftUI

struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SessionRecord.date, order: .reverse) private var sessions: [SessionRecord]
    @Binding var recording: Bool
    let onGuide: () -> Void
    @State private var confirmingClear = false
    @State private var coaching = false
    @State private var place: Place?

    private enum Place: Hashable {
        case insights, videos(VideoTopic), session(SessionRecord)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                summary.frame(height: 230)
                if !sessions.isEmpty { shortcuts }
                if !sessions.isEmpty {
                    HStack {
                        Text("Sessions").font(.title3.bold())
                        Spacer()
                        Button("Clear all", role: .destructive) { leaveCoach { confirmingClear = true } }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.miss)
                            .frame(minHeight: 44)
                    }
                    .padding(.horizontal, 6)
                }
                List {
                    ForEach(sessions) { session in
                        Button { leaveCoach { place = .session(session) } } label: { row(session) }
                            .buttonStyle(.plain)
                            .listRowInsets(EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                    .onDelete(perform: delete)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .overlay {
                    if sessions.isEmpty {
                        ContentUnavailableView("No sessions yet", systemImage: "basketball",
                                               description: Text("Prop the phone up and start one."))
                    }
                }
                Button("New session", systemImage: "plus") { leaveCoach { recording = true } }
                    .buttonStyle(PrimaryButtonStyle())
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Theme.ground.ignoresSafeArea())
            .foregroundStyle(Theme.ink)
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(item: $place) { place in
                switch place {
                case .insights: InsightsView()
                case .videos(let topic): VideosView(topic: topic)
                case .session(let session): ResultsView(session: session)
                }
            }
            .fullScreenCover(isPresented: $recording) { SessionFlowView() }
            .sheet(isPresented: $coaching) { CoachView(profile: PlayerProfile(records: sessions)) }
            // During a session the coach is on the recording screen instead.
            .onChange(of: recording) { if recording { coaching = false } }
            .confirmationDialog("Clear all sessions?", isPresented: $confirmingClear,
                                titleVisibility: .visible) {
                Button("Delete all sessions and videos", role: .destructive) {
                    Cleanup.removeAll(context)
                }
            } message: {
                Text("This deletes every session and recorded video from this phone. It can\u{2019}t be undone.")
            }
        }
    }

    private var summary: some View {
        let total = Stats(sessions.flatMap(\.shots).map { ($0.zone, $0.result) })
        let recent = sessions.filter { !$0.shots.isEmpty }.prefix(10).reversed()
            .compactMap { Stats($0.shots.map { ($0.zone, $0.result) }).percentage }
        return VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("ShotVision").font(.title2.bold())
                    Spacer()
                    Button { leaveCoach(onGuide) } label: {
                        CircleIcon(symbol: "questionmark", fill: .white.opacity(0.18), tint: .white)
                    }
                    .accessibilityLabel("How it works")
                }
                Spacer(minLength: 0)
                BigPercentage(value: total.percentage)
                Text("\(total.makes) of \(total.attempts) all time").font(.subheadline).opacity(0.85)
                if recent.count > 1 {
                    SessionBars(values: recent, bar: .white.opacity(0.35), latest: .white)
                        .frame(maxHeight: 56)
                }
            }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Theme.hero, in: .rect(cornerRadius: Theme.radius))
    }

    private var shortcuts: some View {
        HStack(spacing: 8) {
            Button { leaveCoach { place = .insights } } label: { shortcut("Insights", "chart.dots.scatter") }
            Button { coaching = true } label: { shortcut("Coach", "bubble.left.fill") }
            Button { leaveCoach { place = .videos(PlayerProfile(records: sessions).topic) } }
                label: { shortcut("Videos", "play.rectangle.fill") }
        }
    }

    /// The coach card leaves the screen behind it usable, so going anywhere else puts it away.
    private func leaveCoach(_ go: () -> Void) {
        coaching = false
        go()
    }

    private func shortcut(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1).minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 28)
            .card(padding: 10)
    }

    private func row(_ session: SessionRecord) -> some View {
        let stats = Stats(session.shots.map { ($0.zone, $0.result) })
        return HStack(spacing: 14) {
            Image(systemName: "basketball.fill")
                .foregroundStyle(Theme.accent)
                .frame(width: 44, height: 44)
                .background(Theme.ground, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.date, format: .dateTime.month().day().hour().minute()).font(.headline)
                Text(CourtType(rawValue: session.courtType)?.title ?? session.courtType)
                    .font(.subheadline).foregroundStyle(Theme.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(stats.percentage.map { "\($0)%" } ?? "–").font(.title2.bold())
                Text("\(stats.makes)/\(stats.attempts)").font(.subheadline).foregroundStyle(Theme.secondary)
            }
            .monospacedDigit()
        }
        .card(padding: 14)
    }

    private func delete(_ offsets: IndexSet) {
        for index in offsets {
            let session = sessions[index]
            if let video = session.videoFile { SessionFiles.delete(videoName: video, sidecarsToo: true) }
            context.delete(session)
        }
    }
}
