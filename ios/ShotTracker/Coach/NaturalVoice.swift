import FluidAudio
import Foundation

/// Kokoro 82M, run on the phone from files inside the app. Nothing is downloaded.
actor NaturalVoice {
    static let shared = NaturalVoice()

    private var manager: KokoroAneManager?
    private var loading: Task<KokoroAneManager, Error>?
    private static let busy = "naturalVoice.busy", crashes = "naturalVoice.crashes"

    private static var folder: URL? {
        guard let url = Bundle.main.url(forResource: "KokoroVoice", withExtension: nil),
              FileManager.default.fileExists(atPath: url.appending(path: "kokoro-82m-coreml/ANE/af_heart.bin").path)
        else { return nil }
        return url
    }

    /// Core ML has crashed inside this model on some iOS versions, which no code can catch. A flag
    /// left up from last time means the app died mid-speech; twice, and Apple's voice takes over.
    private static let healthy: Bool = {
        let store = UserDefaults.standard
        if store.bool(forKey: busy) {
            store.set(false, forKey: busy)
            store.set(store.integer(forKey: crashes) + 1, forKey: crashes)
        }
        return store.integer(forKey: crashes) < 2
    }()

    static var isAvailable: Bool { folder != nil && healthy }

    /// The first load on a phone is slow while Core ML prepares the model; later ones are quick.
    func prepare() async throws { _ = try await ready() }

    private func ready() async throws -> KokoroAneManager {
        if let manager { return manager }
        if let loading { return try await loading.value }
        guard Self.isAvailable, let folder = Self.folder else { throw CocoaError(.featureUnsupported) }
        let task = Task {
            // Replies are spoken a sentence at a time, always short enough for the smaller vocoder.
            let made = KokoroAneManager(directory: folder, vocoderPrecision: .float16)
            try await Self.guarded { try await made.initialize() }
            return made
        }
        loading = task
        defer { loading = nil }
        let made = try await task.value
        manager = made
        return made
    }

    /// A WAV file of one sentence.
    func audio(for sentence: String) async throws -> Data {
        let manager = try await ready()
        return try await Self.guarded { try await manager.synthesize(text: sentence) }
    }

    private static func guarded<T>(_ work: () async throws -> T) async throws -> T {
        UserDefaults.standard.set(true, forKey: busy)
        defer { UserDefaults.standard.set(false, forKey: busy) }
        return try await work()
    }
}
