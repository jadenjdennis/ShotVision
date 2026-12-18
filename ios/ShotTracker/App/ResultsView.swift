import AVKit
import SwiftData
import SwiftUI

struct ResultsView: View {
    @Bindable var session: SessionRecord
    @State private var confirmingDelete = false
    @State private var playback: Playback?

    private var shots: [(zone: String, result: String)] { session.shots.map { ($0.zone, $0.result) } }

    var body: some View {
        HStack(spacing: 0) {
            List {
                row("Total", Stats(shots))
                ForEach(Zone.allCases, id: \.self) { zone in
                    let stats = Stats(shots, zone: zone)
                    if zone != .unknown || stats.attempts > 0 { row(zone.title, stats) }
                }
                if let video = session.videoFile {
                    Button("Watch video", systemImage: "play.circle") { playback = Playback(video, at: 0) }
                }
                if !session.shots.isEmpty {
                    Section("Shots") {
                        let ordered = session.shots.sorted { $0.releaseTime < $1.releaseTime }
                        ForEach(Array(ordered.enumerated()), id: \.offset) { number, shot in
                            Button {
                                // Start a little before the release.
                                if let video = session.videoFile {
                                    playback = Playback(video, at: max(shot.releaseTime - 2, 0))
                                }
                            } label: {
                                LabeledContent("\(number + 1). \(time(shot.releaseTime))") {
                                    Text("\(shot.result == ShotResult.make.rawValue ? "Make" : "Miss") · "
                                         + (Zone(rawValue: shot.zone)?.title ?? shot.zone))
                                }
                            }
                            .disabled(session.videoFile == nil)
                        }
                    }
                }
                if session.videoFile != nil {
                    Button("Delete video, keep stats", role: .destructive) { confirmingDelete = true }
                }
            }
            .frame(maxWidth: 320)
            ShotChart(court: CourtType(rawValue: session.courtType) ?? .highSchool, shots: session.shots)
                .padding()
        }
        .navigationTitle(session.date.formatted(date: .abbreviated, time: .shortened))
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $playback) { PlayerView(playback: $0) }
        .confirmationDialog("Delete this video?", isPresented: $confirmingDelete) {
            Button("Delete video", role: .destructive) {
                if let video = session.videoFile { SessionFiles.delete(videoName: video, sidecarsToo: false) }
                session.videoFile = nil
            }
        }
    }

    private func time(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    }

    private func row(_ title: String, _ stats: Stats) -> some View {
        LabeledContent(title) { Text(stats.summary).monospacedDigit() }
    }
}

struct Playback: Identifiable {
    let id = UUID()
    let url: URL
    let start: Double

    init(_ video: String, at start: Double) {
        url = SessionFiles.folder.appending(path: video)
        self.start = start
    }
}

/// Plays a session's video from the phone, starting at `playback.start` seconds.
struct PlayerView: View {
    @Environment(\.dismiss) private var dismiss
    let playback: Playback
    @State private var player = AVPlayer()

    var body: some View {
        VideoPlayer(player: player)
            .ignoresSafeArea()
            .overlay(alignment: .topTrailing) {
                Button("Done") { dismiss() }.buttonStyle(.borderedProminent).padding()
            }
            .onAppear {
                player.replaceCurrentItem(with: AVPlayerItem(url: playback.url))
                player.seek(to: CMTime(seconds: playback.start, preferredTimescale: 600),
                            toleranceBefore: .zero, toleranceAfter: .zero)
                player.play()
            }
            .onDisappear { player.pause() }
    }
}

/// Half court, rim at the top. Filled circle = make, cross = miss.
struct ShotChart: View {
    let court: CourtType
    let shots: [ShotRecord]

    var body: some View {
        Canvas { context, size in
            let halfWidth = 25.0, top = -CourtGeometry.rimFromBaseline, depth = 40.0
            let scale = min(size.width / (2 * halfWidth), size.height / depth)
            func at(_ x: Double, _ y: Double) -> CGPoint {
                CGPoint(x: size.width / 2 + x * scale, y: (y - top) * scale)
            }
            func path(_ points: [CGPoint], closed: Bool = false) -> Path {
                var p = Path()
                p.addLines(points.map { at($0.x, $0.y) })
                if closed { p.closeSubpath() }
                return p
            }
            let lines = GraphicsContext.Shading.color(.secondary)
            context.stroke(path([CGPoint(x: -halfWidth, y: top), CGPoint(x: halfWidth, y: top)]), with: lines)
            context.stroke(path(CourtGeometry.paintCorners(court), closed: true), with: lines)
            context.stroke(path(CourtGeometry.threePointLine(court)), with: lines)
            let rim = at(0, 0), r = 0.75 * scale
            context.stroke(Path(ellipseIn: CGRect(x: rim.x - r, y: rim.y - r, width: 2 * r, height: 2 * r)),
                           with: .color(.orange), lineWidth: 2)
            for shot in shots {
                guard let x = shot.courtX, let y = shot.courtY else { continue }
                let p = at(x, y)
                if shot.result == ShotResult.make.rawValue {
                    context.fill(Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)),
                                 with: .color(.green))
                } else {
                    var cross = Path()
                    cross.move(to: CGPoint(x: p.x - 5, y: p.y - 5))
                    cross.addLine(to: CGPoint(x: p.x + 5, y: p.y + 5))
                    cross.move(to: CGPoint(x: p.x + 5, y: p.y - 5))
                    cross.addLine(to: CGPoint(x: p.x - 5, y: p.y + 5))
                    context.stroke(cross, with: .color(.red), lineWidth: 2)
                }
            }
        }
        .accessibilityLabel("Shot chart")
    }
}
