import SwiftData
import SwiftUI

struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SessionRecord.date, order: .reverse) private var sessions: [SessionRecord]
    @Binding var recording: Bool
    let onGuide: () -> Void

    var body: some View {
        NavigationStack {
            HStack(spacing: 16) {
                summary.frame(maxWidth: 320)
                List {
                    ForEach(sessions) { session in
                        row(session)
                            .background {  // keeps the list's chevron off the card
                                NavigationLink("") { ResultsView(session: session) }.opacity(0)
                            }
                            .listRowInsets(EdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10))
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
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Theme.ground.ignoresSafeArea())
            .foregroundStyle(Theme.ink)
            .toolbarVisibility(.hidden, for: .navigationBar)
            .fullScreenCover(isPresented: $recording) { SessionFlowView() }
        }
    }

    private var summary: some View {
        let total = Stats(sessions.flatMap(\.shots).map { ($0.zone, $0.result) })
        let recent = sessions.filter { !$0.shots.isEmpty }.prefix(10).reversed()
            .compactMap { Stats($0.shots.map { ($0.zone, $0.result) }).percentage }
        return VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("ShotVision").font(.title2.bold())
                    Spacer()
                    Button(action: onGuide) {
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
            Button("New session", systemImage: "plus") { recording = true }
                .buttonStyle(PrimaryButtonStyle())
        }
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
