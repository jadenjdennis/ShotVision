import SwiftUI

struct RecordingView: View {
    let runner: SessionRunner
    let camera: CameraController
    let coachMode: CoachMode
    let saving: Bool
    let onStop: () -> Void

    var body: some View {
        let live = runner.live
        ZStack {
            CameraPreview(session: camera.session).ignoresSafeArea()
            Canvas { context, size in
                // The capture preset is fixed at 1920x1080.
                let fit = ImageFit(image: CGSize(width: 1920, height: 1080), view: size)
                let calibration = live.calibration ?? runner.calibration
                // Court lines, so a bad calibration is visible while there is time to redo it.
                let lines = calibration.outline
                for run in lines.three + lines.key + lines.circle {
                    var path = Path()
                    path.addLines(run.map(fit.toView))
                    context.stroke(path, with: .color(.green.opacity(0.6)), lineWidth: 1)
                }
                let rim = calibration.rim
                var line = Path()
                line.addLines([fit.toView(rim.left), fit.toView(rim.right)])
                context.stroke(line, with: .color(.yellow), lineWidth: 3)
                for (age, point) in live.trail.enumerated() {
                    let p = fit.toView(point), r = 2 + Double(age) / 5
                    context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)),
                                 with: .color(.cyan.opacity(Double(age + 1) / Double(live.trail.count))))
                }
                if let ball = live.ball {
                    let p = fit.toView(ball), r = live.ballRadius * fit.scale
                    context.stroke(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)),
                                   with: .color(.green), lineWidth: 2)
                }
            }
            .ignoresSafeArea()
            VStack {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(live.shots.filter { $0.result == .make }.count)/\(live.shots.count)")
                            .font(.system(size: 44, weight: .bold)).tracking(-1).monospacedDigit()
                        if let last = live.shots.last {
                            Text("\(last.result == .make ? "Make" : "Miss") · \(last.zone.title)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(last.result == .make ? Theme.make : Theme.miss)
                        }
                    }
                    .card(padding: 14)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Label(Duration.seconds(live.elapsed).formatted(.time(pattern: .minuteSecond)),
                              systemImage: "record.circle")
                            .font(.headline).monospacedDigit()
                        Text("\(runner.detectorName) · \(Int(live.fps.rounded())) fps")
                            .font(.caption2).foregroundStyle(Theme.secondary)
                    }
                    .card(padding: 12)
                }
                Spacer()
                // Low on the screen, so it never covers the backboard or the shooter.
                ForEach([live.warning, live.thermal].compactMap { $0 }, id: \.self) { message in
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .card(padding: 12)
                }
                if let words = coachMode.voice.listening ? listening : coachMode.voice.problem ?? coachMode.caption {
                    Text(words).font(.subheadline.weight(.medium)).lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .card(padding: 12)
                        .frame(maxWidth: 520)
                }
                ZStack {
                    Button(saving ? "Saving…" : "Stop", action: onStop)
                        .buttonStyle(PrimaryButtonStyle(tint: Theme.miss))
                        .frame(maxWidth: 200)
                        .disabled(saving)
                    HStack(spacing: 12) {
                        Spacer()
                        if coachMode.on, coachMode.voice.canListen {
                            Button(action: coachMode.talk) {
                                CircleIcon(symbol: coachMode.voice.listening ? "stop.fill" : "mic.fill",
                                           fill: coachMode.voice.listening ? Theme.accent : Theme.ink, tint: .white)
                            }
                            .disabled(coachMode.coach.thinking)
                            .accessibilityLabel(coachMode.voice.listening ? "Stop listening" : "Ask the coach")
                        }
                        Button { coachMode.turn(!coachMode.on) } label: {
                            Label(coachMode.on ? "Coach on" : "Coach off",
                                  systemImage: coachMode.on ? "speaker.wave.2.fill" : "speaker.slash")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .frame(minHeight: 44)
                                .background(Theme.card, in: .capsule)
                        }
                    }
                    .disabled(saving)
                }
            }
            .padding()
            .foregroundStyle(Theme.ink)
        }
        .onChange(of: live.shots.count) { coachMode.saw(live.shots, at: live.elapsed) }
    }

    private var listening: String { coachMode.voice.heard.isEmpty ? "Listening…" : coachMode.voice.heard }
}
