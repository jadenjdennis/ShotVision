import SwiftUI

/// One reply at a time with a few things to tap. Half height, so the app behind stays usable.
struct CoachView: View {
    @State private var coach: Coach
    @State private var voice = CoachVoice()
    @State private var watching = false
    @AppStorage("coachSpeaks") private var speaks = false
    @Environment(\.dismiss) private var dismiss

    init(facts: CoachFacts) { _coach = State(initialValue: Coach(facts: facts)) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if voice.listening {
                            Text(voice.heard.isEmpty ? "Listening…" : voice.heard)
                                .foregroundStyle(Theme.secondary)
                        } else if coach.thinking {
                            ProgressView().frame(maxWidth: .infinity, minHeight: 60)
                        } else {
                            Text(coach.turn.text)
                        }
                        if let problem = voice.problem {
                            Text(problem).font(.footnote).foregroundStyle(Theme.miss)
                        }
                    }
                    .font(.title3.weight(.medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .scrollBounceBehavior(.basedOnSize)
                choices
                if voice.canListen { microphone }
                if !coach.usesModel && !coach.facts.lines.isEmpty {
                    Text("Basic tips. Turn on Apple Intelligence for full conversations.")
                        .font(.caption).foregroundStyle(Theme.secondary)
                }
            }
            .padding(20)
            .background(Theme.ground.ignoresSafeArea())
            .foregroundStyle(Theme.ink)
            .navigationTitle("Coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(speaks ? "Turn voice off" : "Turn voice on",
                           systemImage: speaks ? "speaker.wave.2.fill" : "speaker.slash") {
                        speaks.toggle()
                        if speaks { voice.say(coach.turn.text) } else { voice.hush() }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
            .navigationDestination(isPresented: $watching) { VideosView(topic: coach.facts.topic) }
        }
        .presentationDetents([.medium, .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .onAppear { if speaks { voice.say(coach.turn.text) } }
        .onDisappear { voice.cancel() }
    }

    private var choices: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
            ForEach(coach.turn.choices, id: \.self) { choice in
                Button { ask(choice) } label: { chip { Text(choice) } }
            }
            Button { voice.cancel(); watching = true } label: {
                chip { Label("Show me a video", systemImage: "play.rectangle") }
            }
        }
        .buttonStyle(.plain)
        .opacity(coach.thinking || voice.listening ? 0.55 : 1)
        .disabled(coach.thinking || voice.listening)
    }

    private func chip(@ViewBuilder _ label: () -> some View) -> some View {
        label()
            .font(.subheadline.weight(.semibold))
            .lineLimit(2).minimumScaleFactor(0.8)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(Theme.card, in: .rect(cornerRadius: Theme.radius))
            .contentShape(.rect)
    }

    private var microphone: some View {
        Button(voice.listening ? "Stop" : "Talk", systemImage: voice.listening ? "stop.fill" : "mic.fill") {
            if voice.listening { voice.finish() } else { Task { await voice.listen(ask) } }
        }
        .buttonStyle(PrimaryButtonStyle(tint: voice.listening ? Theme.accent : Theme.ink))
        .disabled(coach.thinking)
    }

    private func ask(_ question: String) {
        voice.hush()
        Task {
            await coach.ask(question)
            if speaks { voice.say(coach.turn.text) }
        }
    }
}
