import SwiftUI

/// A chat. Tap a suggestion, type, or talk. Half height, so the app behind stays usable.
struct CoachView: View {
    @State private var coach: Coach
    @State private var voice = CoachVoice()
    @State private var watching = false
    @State private var browsing = false
    @State private var keeper: ChatKeeper?
    @State private var draft = ""
    @State private var height = PresentationDetent.medium
    @FocusState private var typing: Bool
    @AppStorage("coachSpeaks") private var speaks = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    init(profile: PlayerProfile) { _coach = State(initialValue: Coach(profile: profile)) }

    private var busy: Bool { coach.thinking || voice.listening }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                conversation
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
                        if speaks { voice.say(coach.latest?.text ?? "") } else { voice.hush() }
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button("Chats", systemImage: "clock.arrow.circlepath") { voice.cancel(); browsing = true }
                        .disabled(busy)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New chat", systemImage: "square.and.pencil", action: startOver)
                        .disabled(busy || !coach.messages.contains(where: \.mine))
                }
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
            .navigationDestination(isPresented: $browsing) {
                ChatsView(onOpen: reopen, onDelete: { if $0 === keeper?.chat { startOver() } })
            }
            .navigationDestination(isPresented: $watching) { VideosView(topic: coach.profile.topic) }
        }
        .presentationDetents([.medium, .large], selection: $height)
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .onChange(of: typing) { if typing { height = .large } }  // room for the keyboard
        .onAppear {
            guard keeper == nil else { return }  // back from another page
            let made = ChatKeeper(context)
            keeper = made
            coach.onChange = { made.save($0) }
            if speaks { voice.say(coach.latest?.text ?? "") } }
        .onDisappear { voice.cancel() }
    }

    private func startOver() {
        voice.cancel()
        keeper?.open(nil)
        coach.startOver()
    }

    private func reopen(_ chat: ChatRecord) {
        keeper?.open(chat)
        coach.resume(chat.messages)
        browsing = false
    }

    private var conversation: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(coach.messages) { message in bubble(message).id(message.id) }
                    if voice.listening {
                        Text(voice.heard.isEmpty ? "Listening…" : voice.heard)
                            .foregroundStyle(Theme.secondary)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    if coach.thinking { ProgressView().padding(.vertical, 6).accessibilityLabel("Coach is thinking") }
                    if let problem = voice.problem {
                        Text(problem).font(.footnote).foregroundStyle(Theme.miss)
                    }
                    if voice.warming {
                        Text("Getting the voice ready…").font(.footnote).foregroundStyle(Theme.secondary)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .font(.body)
                .padding(.horizontal, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: coach.messages.last?.id) { follow(scroll) }
            .onChange(of: busy) { follow(scroll) }
            .onChange(of: typing) { follow(scroll) }
        }
    }

    /// A long reply is read from its top, so that is what is brought into view.
    private func follow(_ scroll: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) {
            if !busy, let last = coach.messages.last, !last.mine, coach.messages.count > 1 {
                scroll.scrollTo(last.id, anchor: .top)
            } else if coach.messages.count > 1 || busy {
                scroll.scrollTo("end", anchor: .bottom)
            }
        }
    }

    @ViewBuilder private func bubble(_ message: CoachMessage) -> some View {
        if message.mine {
            Text(message.text)
                .foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Theme.ink, in: .rect(cornerRadius: 18))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 48)
                .accessibilityLabel("You: \(message.text)")
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text(message.text).textSelection(.enabled)
                if !message.steps.isEmpty { steps(message.steps) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func steps(_ steps: [CoachStep]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(steps.enumerated()), id: \.offset) { number, step in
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
                ForEach(coach.choices, id: \.self) { choice in
                    Button(choice) { ask(choice, suggested: true) }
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
            TextField("Ask anything about basketball", text: $draft)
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
                    if voice.listening { voice.finish() } else { Task { await voice.listen { ask($0) } } }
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

    private func ask(_ question: String, suggested: Bool = false) {
        voice.hush()
        Task {
            await coach.ask(question, suggested: suggested)
            if speaks { voice.say(coach.latest?.text ?? "") }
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
