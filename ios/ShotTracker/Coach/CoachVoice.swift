import AVFoundation
import Observation
import Speech

/// Speaks replies and hears questions, both on the phone. Audio is never saved or sent.
@MainActor @Observable
final class CoachVoice {
    private(set) var listening = false
    private(set) var heard = ""
    private(set) var problem: String?

    /// True while the natural voice loads, which is slow the first time.
    private(set) var warming = false

    private(set) var speaking = false

    @ObservationIgnored private let speaker = AVSpeechSynthesizer()
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var speech: Task<Void, Never>?
    @ObservationIgnored private let recognizer = SFSpeechRecognizer()
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var silence: Task<Void, Never>?
    @ObservationIgnored private var onQuestion: ((String) -> Void)?

    /// Without on-device recognition the audio would go to Apple, so there is no microphone then.
    var canListen: Bool { recognizer?.supportsOnDeviceRecognition ?? false }

    /// `plainly` keeps to Apple's voice, which is light and safe while recording.
    func say(_ text: String, plainly: Bool = false) {
        hush()
        speaking = true
        speech = Task {
            var left = Self.sentences(text)
            if !plainly, NaturalVoice.isAvailable {
                warming = true
                try? await NaturalVoice.shared.prepare()
                warming = false
                // Each sentence is made while the one before it plays.
                var next = left.first.map(Self.make)
                while let audio = await next?.value, !Task.isCancelled {
                    left.removeFirst()
                    next = left.first.map(Self.make)
                    await play(audio)
                }
            }
            guard !Task.isCancelled else { return }
            if !left.isEmpty { await speakPlainly(left.joined(separator: " ")) }
            if !Task.isCancelled {
                release()
                speaking = false
            }
        }
    }

    func hush() {
        speech?.cancel()
        speech = nil
        (warming, speaking) = (false, false)
        speaker.stopSpeaking(at: .immediate)
        if player != nil { release() }
    }

    private func release() {
        player?.stop()
        player = nil
        // Lets the player's music come back up.
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private static func make(_ sentence: String) -> Task<Data?, Never> {
        Task { try? await NaturalVoice.shared.audio(for: sentence) }
    }

    private func play(_ audio: Data) async {
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: .duckOthers)
        guard let player = try? AVAudioPlayer(data: audio), player.play() else { return }
        self.player = player
        while player.isPlaying && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(40)) }
    }

    /// Apple's voice, the best one installed, when the natural one cannot be used.
    private func speakPlainly(_ text: String) async {
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: .duckOthers)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "en-US" }
            .max { $0.quality.rawValue < $1.quality.rawValue }
        speaker.speak(utterance)
        while speaker.isSpeaking && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
    }

    /// Kokoro reads "ft" as letters.
    nonisolated static func sentences(_ text: String) -> [String] {
        var found: [String] = []
        let text = text.replacing(/\bft\b/, with: "feet")
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, _ in
            let trimmed = sentence?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !trimmed.isEmpty { found.append(trimmed) }
        }
        return found
    }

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
