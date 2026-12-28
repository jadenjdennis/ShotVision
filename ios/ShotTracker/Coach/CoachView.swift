import SwiftUI

/// One reply at a time. Tap a choice, type, or talk. Half height, so the app behind stays usable.
struct CoachView: View {
    @State private var coach: Coach
    @State private var voice = CoachVoice()
    @State private var watching = false
    @State private var draft = ""
    @State private var height = PresentationDetent.medium
    @FocusState private var typing: Bool
    @AppStorage("coachSpeaks") private var speaks = false
    @Environment(\.dismiss) private var dismiss

    init(profile: PlayerProfile) { _coach = State(initialValue: Coach(profile: profile)) }

    private var busy: Bool { coach.thinking || voice.listening }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                ScrollView { reply }.scrollBounceBehavior(.basedOnSize)
                choices
                entry
            }
            .padding(.vertical, 16)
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
            .navigationDestination(isPresented: $watching) { VideosView(topic: coach.profile.topic) }
        }
        .presentationDetents([.medium, .large], selection: $height)
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .onChange(of: typing) { if typing { height = .large } }  // room for the keyboard
        .onAppear { if speaks { voice.say(coach.turn.text) } }
        .onDisappear { voice.cancel() }
    }

    private var reply: some View {
        VStack(alignment: .leading, spacing: 12) {
            if voice.listening {
                Text(voice.heard.isEmpty ? "Listening…" : voice.heard).foregroundStyle(Theme.secondary)
            } else if coach.thinking {
                ProgressView().frame(maxWidth: .infinity, minHeight: 60)
            } else {
                Text(coach.turn.text)
                if !coach.turn.steps.isEmpty { steps }
            }
            if let problem = voice.problem {
                Text(problem).font(.footnote).foregroundStyle(Theme.miss)
            }
            if voice.warming {
                Text("Getting the voice ready…").font(.footnote).foregroundStyle(Theme.secondary)
            }
        }
        .font(.body.weight(.medium))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(coach.turn.steps.enumerated()), id: \.offset) { number, step in
                HStack(alignment: .top, spacing: 12) {
                    Text("\(number + 1)").font(.subheadline.bold())
                        .frame(width: 28, height: 28).background(Theme.ground, in: .circle)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title).font(.subheadline.bold())
                        Text(step.detail).font(.subheadline).foregroundStyle(Theme.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14)
    }

    private var choices: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(coach.turn.choices, id: \.self) { choice in
                    Button(choice) { ask(choice) }
                }
                Button("Show me a video", systemImage: "play.rectangle") { voice.cancel(); watching = true }
            }
            .buttonStyle(ChipStyle())
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
        }
        .scrollIndicators(.hidden)
        .opacity(busy ? 0.55 : 1)
        .disabled(busy)
    }

    private var entry: some View {
        HStack(spacing: 8) {
            TextField("Ask about your shooting", text: $draft)
                .focused($typing)
                .submitLabel(.send)
                .onSubmit(send)
                .padding(.horizontal, 16)
                .frame(minHeight: 48)
                .background(Theme.card, in: .capsule)
                .disabled(voice.listening)
            if !draft.isEmpty {
                round("arrow.up", "Send", action: send).disabled(busy)
            } else if voice.canListen {
                round(voice.listening ? "stop.fill" : "mic.fill", voice.listening ? "Stop" : "Talk") {
                    if voice.listening { voice.finish() } else { Task { await voice.listen(ask) } }
                }
                .disabled(coach.thinking)
            }
        }
        .padding(.horizontal, 20)
    }

    private func round(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.headline).foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(voice.listening ? Theme.accent : Theme.ink, in: .circle)
        }
        .accessibilityLabel(label)
    }

    private func send() {
        let question = draft
        guard !busy, !question.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        (draft, typing) = ("", false)
        ask(question)
    }

    private func ask(_ question: String) {
        voice.hush()
        Task {
            await coach.ask(question)
            if speaks { voice.say(coach.turn.text) }
        }
    }
}

private struct ChipStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(Theme.card, in: .capsule)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
