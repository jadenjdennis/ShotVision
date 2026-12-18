import AVKit
import SwiftData
import SwiftUI

struct ResultsView: View {
    @Bindable var session: SessionRecord
    @State private var confirmingDelete = false
    @State private var playback: Playback?

    private var shots: [(zone: String, result: String)] { session.shots.map { ($0.zone, $0.result) } }

    var body: some View {
        HStack(spacing: 16) {
            ScrollView {
                VStack(spacing: 12) {
                    total
                    zones
                    if let video = session.videoFile {
                        Button("Watch video", systemImage: "play.fill") { playback = Playback(video, at: 0) }
                            .buttonStyle(PrimaryButtonStyle())
                    }
                    if !session.shots.isEmpty { shotList }
                    if session.videoFile != nil {
                        Button("Delete video, keep stats", role: .destructive) { confirmingDelete = true }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                }
                .padding(4)
            }
            .scrollIndicators(.hidden)
            .frame(maxWidth: 340)
            ShotChart(court: CourtType(rawValue: session.courtType) ?? .highSchool, shots: session.shots)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .card()
                .padding(.vertical, 4)
        }
        .padding(.horizontal, 16)
        .background(Theme.ground.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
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

    private var total: some View {
        let stats = Stats(shots)
        return VStack(alignment: .leading, spacing: 2) {
            BigPercentage(value: stats.percentage)
            Text("\(stats.makes) of \(stats.attempts) total").font(.subheadline).opacity(0.85)
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.hero, in: .rect(cornerRadius: Theme.radius))
    }

    private var zones: some View {
        HStack(spacing: 8) {
            ForEach(Zone.allCases, id: \.self) { zone in
                let stats = Stats(shots, zone: zone)
                if zone != .unknown || stats.attempts > 0 {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(zone.title).font(.caption).foregroundStyle(Theme.secondary)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text(stats.percentage.map { "\($0)%" } ?? "–").font(.title3.bold())
                        Text("\(stats.makes)/\(stats.attempts)").font(.caption).foregroundStyle(Theme.secondary)
                        ProgressView(value: Double(stats.percentage ?? 0), total: 100).tint(Theme.accent)
                    }
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(padding: 10)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var shotList: some View {
        let ordered = session.shots.sorted { $0.releaseTime < $1.releaseTime }
        return LazyVStack(spacing: 0) {
            ForEach(Array(ordered.enumerated()), id: \.offset) { number, shot in
                let made = shot.result == ShotResult.make.rawValue
                Button {
                    // Start a little before the release.
                    if let video = session.videoFile {
                        playback = Playback(video, at: max(shot.releaseTime - 2, 0))
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: made ? "checkmark" : "xmark")
                            .font(.subheadline.bold())
                            .foregroundStyle(made ? Theme.make : Theme.miss)
                            .frame(width: 32, height: 32)
                            .background(Theme.ground, in: .circle)
                        Text("\(number + 1). \(time(shot.releaseTime))").monospacedDigit()
                        Spacer()
                        Text("\(made ? "Make" : "Miss") · " + (Zone(rawValue: shot.zone)?.title ?? shot.zone))
                            .font(.subheadline).foregroundStyle(Theme.secondary)
                    }
                    .frame(minHeight: 48)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(session.videoFile == nil)
            }
        }
        .card(padding: 12)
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
            let lines = GraphicsContext.Shading.color(Theme.ink.opacity(0.28))
            context.stroke(path([CGPoint(x: -halfWidth, y: top), CGPoint(x: halfWidth, y: top)]), with: lines)
            context.stroke(path(CourtGeometry.paintCorners(court), closed: true), with: lines)
            context.stroke(path(CourtGeometry.threePointLine(court)), with: lines)
            let rim = at(0, 0), r = 0.75 * scale
            context.stroke(Path(ellipseIn: CGRect(x: rim.x - r, y: rim.y - r, width: 2 * r, height: 2 * r)),
                           with: .color(Theme.accent), lineWidth: 2)
            for shot in shots {
                guard let x = shot.courtX, let y = shot.courtY else { continue }
                let p = at(x, y)
                if shot.result == ShotResult.make.rawValue {
                    context.fill(Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)),
                                 with: .color(Theme.make))
                } else {
                    var cross = Path()
                    cross.move(to: CGPoint(x: p.x - 5, y: p.y - 5))
                    cross.addLine(to: CGPoint(x: p.x + 5, y: p.y + 5))
                    cross.move(to: CGPoint(x: p.x + 5, y: p.y - 5))
                    cross.addLine(to: CGPoint(x: p.x - 5, y: p.y + 5))
                    context.stroke(cross, with: .color(Theme.miss), lineWidth: 2)
                }
            }
        }
        .accessibilityLabel("Shot chart")
    }
}
