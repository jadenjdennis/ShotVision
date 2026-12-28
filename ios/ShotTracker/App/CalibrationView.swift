import SwiftUI

/// The court is found automatically and shown with six draggable points. If it cannot be
/// found, or on request, the six points are tapped instead. Drag to aim, lift to place.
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
    @State private var searching = true
    @State private var proposal: LineSnapper.Found?  // nil when tapping by hand
    @State private var moving: Int?  // the point being dragged
    @State private var missed = false  // the search ran and found nothing

    private let names = CourtGeometry.paintCornerNames
        + ["Rim: widest point, left", "Rim: widest point, right"]

    private var untouched: Bool { proposal.map { $0.paint + $0.rim == taps } ?? false }

    private var pixelSize: CGSize {
        CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
    }

    private var calibration: Calibration? {
        guard taps.count == 6 else { return nil }
        let paint: [CGPoint]
        if let proposal {
            // The far points are where the paint stops, not the baseline, so they are
            // never used as corners without a fit.
            guard let corners = untouched ? proposal.court : fitted?.paint else { return nil }
            paint = corners
        } else {
            paint = useFit ? fitted?.paint ?? Array(taps.prefix(4)) : Array(taps.prefix(4))
        }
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
                    .onChanged { value in
                        guard !searching else { return }
                        if drag == nil && taps.count == 6 {
                            moving = nearest(to: value.startLocation, fit)
                        }
                        // With all six placed, only a drag that starts on a point does anything.
                        if taps.count < 6 || moving != nil { drag = value.location }
                    }
                    .onEnded { value in
                        defer { (drag, moving) = (nil, nil) }
                        guard !searching else { return }
                        if let moving {
                            taps[moving] = fit.toImage(value.location)
                        } else if taps.count < 6 {
                            taps.append(fit.toImage(value.location))
                        }
                    })
            }
            .ignoresSafeArea()
            VStack {
                Text(prompt).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink).card(padding: 12)
                Spacer()
                if searching {
                    ProgressView().controlSize(.large)
                    Spacer()
                    Button("Tap it myself") { searching = false }.buttonStyle(SecondaryButtonStyle())
                } else if proposal != nil {
                    Button("Start recording") {
                        if let calibration { onDone(calibration) }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .fixedSize()
                    .disabled(calibration == nil)
                }
                HStack {
                    Spacer()
                    Menu {
                        Button("Retake", systemImage: "arrow.counterclockwise", action: onRetake)
                        if proposal != nil {
                            Button("Tap it myself", systemImage: "hand.tap") {
                                (proposal, taps) = (nil, [])
                            }
                        } else {
                            Button("Undo", systemImage: "arrow.uturn.backward") { _ = taps.popLast() }
                                .disabled(taps.isEmpty)
                        }
                        if fitted != nil && proposal == nil {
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
        .task { await search() }
    }

    private func search() async {
        let snapper = LineSnapper(settings: snapSettings, court: courtType)
        let work = Task.detached(priority: .userInitiated) { [buffer] in snapper.find(buffer) }
        let found = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        // The user may have chosen to tap instead while this ran.
        guard searching, !Task.isCancelled else { return }
        searching = false
        if let found {
            proposal = found
            taps = found.paint + found.rim
        } else {
            missed = true
        }
    }

    /// The placed point under a finger, if any.
    private func nearest(to point: CGPoint, _ fit: ImageFit) -> Int? {
        let away = taps.map { tap in
            let p = fit.toView(tap)
            return hypot(p.x - point.x, p.y - point.y)
        }
        guard let closest = away.indices.min(by: { away[$0] < away[$1] }), away[closest] < 32 else { return nil }
        return closest
    }

    private func fit() {
        fitted = nil
        guard taps.count == 6, !untouched else { return }  // a proposal is already fitted
        fitted = LineSnapper(settings: snapSettings, court: courtType)
            .snap(buffer, paint: Array(taps.prefix(4)), rim: Array(taps.suffix(2)))
    }

    private var prompt: String {
        if searching { return "Finding the court…" }
        if taps.count < 6 {
            let start = missed && taps.isEmpty ? "Couldn't find the lines. Tap: " : ""
            return start + names[taps.count] + "  (left and right as seen facing the hoop)"
        }
        if proposal != nil {
            return calibration == nil ? "Those points do not work. Drag them back, or tap it yourself."
                : "Check the green lines and the rim points. Drag any that are off."
        }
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
