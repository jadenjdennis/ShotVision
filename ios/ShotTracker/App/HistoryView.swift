import SwiftData
import SwiftUI

struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SessionRecord.date, order: .reverse) private var sessions: [SessionRecord]
    @State private var recording = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(sessions) { session in
                    NavigationLink {
                        ResultsView(session: session)
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(session.date, format: .dateTime.month().day().hour().minute())
                                Text(CourtType(rawValue: session.courtType)?.title ?? session.courtType)
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(Stats(session.shots.map { ($0.zone, $0.result) }).summary).monospacedDigit()
                        }
                    }
                }
                .onDelete(perform: delete)
            }
            .overlay {
                if sessions.isEmpty {
                    ContentUnavailableView("No sessions yet", systemImage: "basketball",
                                           description: Text("Prop the phone up and start one."))
                }
            }
            .navigationTitle("Shot Tracker")
            .toolbar {
                Button("New session", systemImage: "plus") { recording = true }
            }
            .fullScreenCover(isPresented: $recording) { SessionFlowView() }
        }
    }

    private func delete(_ offsets: IndexSet) {
        for index in offsets {
            let session = sessions[index]
            if let video = session.videoFile { SessionFiles.delete(videoName: video, sidecarsToo: true) }
            context.delete(session)
        }
    }
}
