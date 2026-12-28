import AVFoundation
import Observation
import Speech

/// Speaks replies and hears questions, both on the phone. Audio is never saved or sent.
@MainActor @Observable
final class CoachVoice {
    private(set) var listening = false
    private(set) var heard = ""
    private(set) var problem: String?

    @ObservationIgnored private let speaker = AVSpeechSynthesizer()
    @ObservationIgnored private let recognizer = SFSpeechRecognizer()
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var silence: Task<Void, Never>?
    @ObservationIgnored private var onQuestion: ((String) -> Void)?

    /// Without on-device recognition the audio would go to Apple, so there is no microphone then.
    var canListen: Bool { recognizer?.supportsOnDeviceRecognition ?? false }

    func say(_ text: String) {
        speaker.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: .duckOthers)
        speaker.speak(AVSpeechUtterance(string: text))
    }

    func hush() { speaker.stopSpeaking(at: .immediate) }

    /// Hears one question and stops by itself after a short silence.
    func listen(_ done: @escaping (String) -> Void) async {
        guard !listening else { return }
        hush()
        (problem, heard) = (nil, "")
        guard await Self.allowed() else {
            problem = "Allow the microphone and speech recognition in Settings to talk to the coach."
            return
        }
        do { try begin(done) } catch {
            problem = "The microphone isn't available right now."
            finish()
        }
    }

    private func begin(_ done: @escaping (String) -> Void) throws {
        guard let recognizer, canListen else { return }
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
        try audio.setActive(true)
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        let input = engine.inputNode, format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { throw CocoaError(.featureUnsupported) }
        Self.tap(input, format, into: request)
        engine.prepare()
        try engine.start()
        (self.request, onQuestion, listening) = (request, done, true)
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString, over = error != nil || result?.isFinal == true
            Task { @MainActor in self?.update(text, over: over) }
        }
        wait(seconds: 6)
    }

    /// Outside the main actor: the audio thread calls the block.
    private nonisolated static func tap(_ input: AVAudioInputNode, _ format: AVAudioFormat,
                                        into request: SFSpeechAudioBufferRecognitionRequest) {
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
    }

    private func update(_ text: String?, over: Bool) {
        guard listening else { return }
        if let text, !text.isEmpty, text != heard {
            heard = text
            wait(seconds: 1.5)
        }
        if over { finish() }
    }

    private func wait(seconds: Double) {
        silence?.cancel()
        silence = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { finish() }
        }
    }

    func finish() {
        silence?.cancel()
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        let (question, reply) = (heard, onQuestion)
        (request, task, onQuestion, listening) = (nil, nil, nil, false)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        if !question.isEmpty { reply?(question) }
    }

    /// Leaves without asking anything.
    func cancel() {
        onQuestion = nil
        if listening { finish() }
        hush()
    }

    private nonisolated static func allowed() async -> Bool {
        let speech = await withCheckedContinuation { done in
            SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) }
        }
        guard speech else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }
}
