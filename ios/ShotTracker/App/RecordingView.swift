import SwiftUI

struct RecordingView: View {
    let runner: SessionRunner
    let camera: CameraController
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
                if let toImage = calibration.toCourt?.inverse {
                    func path(_ points: [CGPoint], closed: Bool = false) -> Path {
                        var p = Path()
                        p.addLines(points.compactMap(toImage.project).map(fit.toView))
                        if closed { p.closeSubpath() }
                        return p
                    }
                    let type = calibration.courtType
                    context.stroke(path(CourtGeometry.threePointLine(type)),
                                   with: .color(.green.opacity(0.6)), lineWidth: 1)
                    context.stroke(path(CourtGeometry.paintCorners(type), closed: true),
                                   with: .color(.green.opacity(0.6)), lineWidth: 1)
                    context.stroke(path(CourtGeometry.freeThrowArc()),
                                   with: .color(.green.opacity(0.6)), lineWidth: 1)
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
                    VStack(alignment: .leading) {
                        Text("\(live.shots.filter { $0.result == .make }.count)/\(live.shots.count)")
                            .font(.system(size: 44, weight: .bold)).monospacedDigit()
                        if let last = live.shots.last {
                            Text("\(last.result == .make ? "Make" : "Miss") · \(last.zone.title)")
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing) {
                        Label(Duration.seconds(live.elapsed).formatted(.time(pattern: .minuteSecond)),
                              systemImage: "record.circle")
                            .monospacedDigit()
                        Text("\(runner.detectorName) · \(Int(live.fps.rounded())) fps")
                            .font(.caption2).opacity(0.6)
                    }
                }
                Spacer()
                // Low on the screen, so it never covers the backboard or the shooter.
                ForEach([live.warning, live.thermal].compactMap { $0 }, id: \.self) { message in
                    Text(message).padding(8).background(.orange, in: .rect(cornerRadius: 8))
                }
                Button(saving ? "Saving…" : "Stop", action: onStop)
                    .buttonStyle(.borderedProminent).tint(.red).disabled(saving)
            }
            .padding()
            .foregroundStyle(.white)
            .shadow(radius: 2)
        }
    }
}
