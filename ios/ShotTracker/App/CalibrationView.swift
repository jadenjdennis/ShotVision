import SwiftUI

/// Six taps on a frozen frame, with a loupe. Drag to aim, lift to place.
struct CalibrationView: View {
    let image: UIImage
    let courtType: CourtType
    /// The frame behind `image`, searched for court paint.
    let buffer: CVPixelBuffer
    let snapSettings: PipelineConfig.SnapSettings
    let onRetake: () -> Void
    let onDone: (Calibration) -> Void

    @State private var taps: [CGPoint] = []  // image pixels
    @State private var drag: CGPoint?  // view points
    @State private var fitted: LineSnapper.Result?  // for the current six taps
    @State private var useFit = true

    private let names = CourtGeometry.paintCornerNames
        + ["Rim: widest point, left", "Rim: widest point, right"]

    private var pixelSize: CGSize {
        CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
    }

    private var calibration: Calibration? {
        guard taps.count == 6 else { return nil }
        let paint = useFit ? fitted?.paint ?? Array(taps.prefix(4)) : Array(taps.prefix(4))
        let value = Calibration(courtType: courtType, paint: paint,
                                rimLeft: taps[4], rimRight: taps[5])
        return value.isValid ? value : nil
    }

    var body: some View {
        ZStack {
            GeometryReader { geometry in
                let fit = ImageFit(image: pixelSize, view: geometry.size)
                ZStack {
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                    Canvas { context, _ in draw(context, fit) }
                    if let drag { loupe(at: drag, fit: fit, size: geometry.size) }
                }
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { drag = $0.location }
                    .onEnded { value in
                        drag = nil
                        if taps.count < 6 { taps.append(fit.toImage(value.location)) }
                    })
            }
            .ignoresSafeArea()
            VStack {
                Text(prompt).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink).card(padding: 12)
                Spacer()
                HStack {
                    Spacer()
                    Menu {
                        Button("Retake", systemImage: "arrow.counterclockwise", action: onRetake)
                        Button("Undo", systemImage: "arrow.uturn.backward") { _ = taps.popLast() }
                            .disabled(taps.isEmpty)
                        if fitted != nil {
                            Toggle("Auto-correct my taps", systemImage: "wand.and.stars", isOn: $useFit)
                        }
                        Button("Start recording", systemImage: "record.circle") {
                            if let calibration { onDone(calibration) }
                        }
                        .disabled(calibration == nil)
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.title2.weight(.semibold))
                            .frame(width: 44, height: 44)
                    }
                    .menuOrder(.fixed)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("Calibration actions")
                }
            }
            .padding()
            .foregroundStyle(.white)
        }
        .onChange(of: taps) { fit() }
    }

    private func fit() {
        fitted = nil
        guard taps.count == 6 else { return }
        fitted = LineSnapper(settings: snapSettings, court: courtType)
            .snap(buffer, paint: Array(taps.prefix(4)), rim: Array(taps.suffix(2)))
    }

    private var prompt: String {
        if taps.count < 6 { return names[taps.count] + "  (left and right as seen facing the hoop)" }
        if calibration == nil { return "Those points do not work. Undo and retry." }
        if !useFit || fitted == nil { return "Using your taps as placed. Check the lines, then record." }
        return fitted?.snapped == true
            ? "Snapped to the painted lines. Check them, then record."
            : "No paint match, so fitted from your taps. Check the lines, then record."
    }

    private func draw(_ context: GraphicsContext, _ fit: ImageFit) {
        for tap in taps {
            let p = fit.toView(tap)
            context.stroke(Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)),
                           with: .color(.yellow), lineWidth: 1.5)
        }
        guard let toImage = calibration?.toCourt?.inverse else { return }
        var arc = Path()
        arc.addLines(CourtGeometry.threePointLine(courtType).compactMap(toImage.project).map(fit.toView))
        context.stroke(arc, with: .color(.green), lineWidth: 2)
        var paint = Path()
        paint.addLines(CourtGeometry.paintCorners(courtType).compactMap(toImage.project).map(fit.toView))
        paint.closeSubpath()
        context.stroke(paint, with: .color(.green), lineWidth: 1)
        var circle = Path()
        circle.addLines(CourtGeometry.freeThrowArc().compactMap(toImage.project).map(fit.toView))
        context.stroke(circle, with: .color(.green), lineWidth: 1)
    }

    /// Magnified view of the point under the finger, shown away from it.
    private func loupe(at point: CGPoint, fit: ImageFit, size: CGSize) -> some View {
        let zoom = 4.0, side = 140.0
        let centre = CGSize(width: point.x - size.width / 2, height: point.y - size.height / 2)
        return Image(uiImage: image).resizable().scaledToFit()
            .frame(width: size.width, height: size.height)
            .scaleEffect(zoom)
            .offset(x: -centre.width * zoom, y: -centre.height * zoom)
            .frame(width: side, height: side)
            .clipShape(.circle)
            .overlay { Image(systemName: "plus").foregroundStyle(.yellow) }
            .overlay { Circle().stroke(.white, lineWidth: 2) }
            .position(x: point.x < size.width / 2 ? size.width - side : side, y: side)
            .allowsHitTesting(false)
    }
}
