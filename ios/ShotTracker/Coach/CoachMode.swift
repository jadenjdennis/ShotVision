import Foundation
import Observation
import SwiftData

/// The coach during a session: speaks up between shots, and answers when the mic is tapped.
@MainActor @Observable
final class CoachMode {
    static let key = "coachMode"

    private(set) var on = false
    /// What it said last, shown for a few seconds in case it was not heard.
    private(set) var caption: String?
    let voice = CoachVoice()
    let coach: Coach

    @ObservationIgnored private var judge: LiveJudge
    @ObservationIgnored private let insights: PipelineConfig.InsightSettings
    @ObservationIgnored private let shotsNow: Box
    @ObservationIgnored private let keeper: ChatKeeper
    @ObservationIgnored private var fade: Task<Void, Never>?

    private final class Box { var shots: [SavedShot] = [] }

    init(profile: PlayerProfile, config: PipelineConfig, context: ModelContext, brain: any CoachBrain = OnDeviceBrain()) {
        let box = Box(), keeper = ChatKeeper(context), insights = config.insights
        (shotsNow, self.keeper, self.insights) = (box, keeper, insights)
        judge = LiveJudge(settings: config.live_coach, insights: insights)
        coach = Coach(profile: profile, brain: brain, brainProblem: {
            // The model would take time and heat that shot tracking needs more.
            ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
                ? "The phone is hot, so ask me that after the session." : OnDeviceBrain.problem
        }, wordLimit: 40, now: { LiveJudge.facts(box.shots, insights: insights) })
        coach.onChange = { keeper.save($0) }
    }

    func turn(_ on: Bool) {
        guard on != self.on else { return }
        self.on = on
        if on { say("Coach mode is on. I'll speak up when it matters.") } else { quiet() }
    }

    /// Call after every new shot, on or off, so turning it on later does not bring up old news.
    func saw(_ shots: [ShotEvent], at time: Double) {
        shotsNow.shots = shots.map(SavedShot.init)
        // It never talks over a question or its own answer.
        let muted = !on || voice.listening || voice.speaking || coach.thinking
        guard let words = judge.comment(on: shotsNow.shots, at: time, muted: muted) else { return }
        say(words)
    }

    func talk() {
        if voice.listening { voice.finish(); return }
        Task {
            await voice.listen { question in
                Task {
                    await self.coach.ask(question)
                    guard self.on, let reply = self.coach.latest?.text else { return }
                    self.say(reply)
                }
            }
        }
    }

    /// The session is over, or coach mode was turned off.
    func quiet() {
        on = false
        fade?.cancel()
        caption = nil
        voice.cancel()
    }

    private func say(_ words: String) {
        caption = words
        // Apple's voice only: the natural one has crashed on some iOS versions, which would
        // lose the recording, and it would compete with shot detection.
        voice.say(words, plainly: true)
        fade?.cancel()
        fade = Task {
            try? await Task.sleep(for: .seconds(4 + Double(words.count) / 15))
            if !Task.isCancelled { caption = nil }
        }
    }
}
