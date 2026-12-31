import SwiftData
import SwiftUI

/// Turn the phone -> placement -> calibration -> recording.
struct SessionFlowView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var camera = CameraController()
    @State private var frames = FrameHolder()
    @State private var courtType = CourtType.highSchool
    @State private var frozen: UIImage?
    @State private var reference: CVPixelBuffer?
    @State private var runner: SessionRunner?
    @State private var error: String?
    @State private var saving = false
    @State private var sideways = false
    @State private var nothingDetected = false
    @State private var coachMode: CoachMode?
    @AppStorage(CoachMode.key) private var coached = false

    private let config = PipelineConfig.bundled()

    var body: some View {
        GeometryReader { geometry in
            Group {
                if sideways {
                    cameraScreens
                } else {
                    RotatePrompt(onTurn: turn, onCancel: { dismiss() })
                }
            }
            .onChange(of: geometry.size.width > geometry.size.height, initial: true) { _, wide in
                if wide && !sideways { turn() }
            }
        }
        .onAppear { Orientation.permit([.portrait, .landscapeRight]) }
        .onDisappear { Orientation.set(.portrait) }
        .alert("No shots detected", isPresented: $nothingDetected) {
            Button("OK") { dismiss() }
        } message: {
            Text("This session was not saved to your list. Its video is still in the Files app.")
        }
    }

    private func turn() {
        sideways = true
        Orientation.set(.landscapeRight)
    }

    private var cameraScreens: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let runner, let coachMode {
                RecordingView(runner: runner, camera: camera, coachMode: coachMode, saving: saving, onStop: finish)
            } else if let frozen, let reference {
                CalibrationView(image: frozen, courtType: courtType, buffer: reference,
                                snapSettings: config.snap,
                                onRetake: { self.frozen = nil }, onDone: record)
            } else {
                placement
            }
        }
        .task {
            camera.onFrame = { [frames] buffer, _ in frames.store(buffer) }
            do { try await camera.start() } catch { self.error = error.localizedDescription }
        }
        .onDisappear {
            coachMode?.quiet()
            camera.onFrame = nil
            camera.stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background, runner != nil { finish() }  // the camera stops in the background
        }
    }

    private var placement: some View {
        ZStack {
            CameraPreview(session: camera.session).ignoresSafeArea()
            VStack {
                HStack(alignment: .top) {
                    Text(error ?? "Landscape, propped and still. Fit the hoop and the whole three-point arc in frame.")
                        .font(.subheadline.weight(.medium))
                        .card(padding: 12)
                    Spacer()
                    Toggle("Coach mode", isOn: $coached)
                        .font(.subheadline.weight(.semibold))
                        .tint(Theme.accent)
                        .fixedSize()
                        .card(padding: 12)
                        .accessibilityHint("The coach speaks between shots when something matters")
                }
                Spacer()
                HStack {
                    Button("Cancel") { dismiss() }.buttonStyle(SecondaryButtonStyle())
                    Spacer()
                    Picker("Court", selection: $courtType) {
                        ForEach(CourtType.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented).frame(maxWidth: 320)
                    .padding(6)
                    .background(Theme.card, in: .capsule)
                    Spacer()
                    Button("Calibrate") {
                        reference = frames.latest
                        frozen = reference?.image
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .fixedSize()
                    .disabled(error != nil)
                }
            }
            .padding()
            .foregroundStyle(Theme.ink)
        }
    }

    private func record(_ calibration: Calibration) {
        guard let reference else { return }
        let url = SessionFiles.folder.appending(path: SessionFiles.newVideoName())
        guard let made = SessionRunner(camera: camera, config: config, calibration: calibration,
                                       reference: reference, videoURL: url) else {
            error = "Could not start recording. Check free space and calibrate again."
            frozen = nil
            return
        }
        UIApplication.shared.isIdleTimerDisabled = true
        let sessions = (try? context.fetch(FetchDescriptor<SessionRecord>())) ?? []
        let mode = CoachMode(profile: PlayerProfile(records: sessions), config: config, context: context)
        coachMode = mode
        made.start()
        runner = made
        mode.turn(coached)
    }

    private func finish() {
        guard let runner, !saving else { return }
        saving = true
        coachMode?.quiet()
        // Lets the video finish writing if the app is going to the background.
        let background = UIApplication.shared.beginBackgroundTask()
        Task {
            defer { UIApplication.shared.endBackgroundTask(background) }
            let (shots, used, videoSaved) = await runner.stop()
            let name = runner.videoURL.lastPathComponent
            let calibration = (try? JSONEncoder().encode(used)) ?? Data()
            try? SessionFiles.writeSidecars(videoName: name, calibration: calibration, shots: shots)
            if videoSaved { SessionFiles.excludeFromBackup(name) }
            guard !shots.isEmpty else {
                nothingDetected = true
                return
            }
            let session = SessionRecord(courtType: used.courtType,
                                        calibration: calibration, videoFile: videoSaved ? name : nil)
            context.insert(session)
            session.shots = shots.map(ShotRecord.init)
            try? context.save()
            dismiss()
        }
    }
}

/// Keeps the newest preview frame for calibration.
final class FrameHolder: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer: CVPixelBuffer?
    private var copied = 0.0

    func store(_ new: CVPixelBuffer) {
        // Copy, a few times a second: holding camera buffers stalls capture.
        let now = CACurrentMediaTime()
        guard now - copied > 0.2, let copy = new.copy() else { return }
        copied = now
        lock.withLock { buffer = copy }
    }

    var latest: CVPixelBuffer? { lock.withLock { buffer } }
}

extension CVPixelBuffer {
    func copy() -> CVPixelBuffer? {
        var out: CVPixelBuffer?
        CVPixelBufferCreate(nil, CVPixelBufferGetWidth(self), CVPixelBufferGetHeight(self),
                            CVPixelBufferGetPixelFormatType(self), nil, &out)
        guard let out else { return nil }
        CVPixelBufferLockBaseAddress(self, .readOnly)
        CVPixelBufferLockBaseAddress(out, [])
        defer {
            CVPixelBufferUnlockBaseAddress(out, [])
            CVPixelBufferUnlockBaseAddress(self, .readOnly)
        }
        guard let from = CVPixelBufferGetBaseAddress(self), let to = CVPixelBufferGetBaseAddress(out)
        else { return nil }
        let (a, b) = (CVPixelBufferGetBytesPerRow(self), CVPixelBufferGetBytesPerRow(out))
        for row in 0..<CVPixelBufferGetHeight(self) {
            memcpy(to + row * b, from + row * a, min(a, b))
        }
        return out
    }
}
