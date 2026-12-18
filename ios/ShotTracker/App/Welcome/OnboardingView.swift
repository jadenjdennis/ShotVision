import AVFoundation
import SwiftUI

/// Four-page first-run guide. Skippable, and replayable from the session list.
struct OnboardingView: View {
    let onDone: () -> Void

    @AppStorage("userName") private var name = ""
    @State private var page = 0
    @State private var camera = AVCaptureDevice.authorizationStatus(for: .video)
    @FocusState private var typing: Bool

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Theme.ground.ignoresSafeArea()
            VStack(spacing: 8) {
                TabView(selection: $page) {
                    welcome.tag(0)
                    step("iphone.gen3.landscape", "Prop it up",
                         [("arrow.up.and.line.horizontal.and.arrow.down", "Around waist height. Too low and the court looks flat, so zones suffer."),
                          ("viewfinder", "Landscape, main 1x lens, with the hoop and the three-point distance in view."),
                          ("hand.raised", "Leave it still once you start.")]).tag(1)
                    step("hand.tap", "Six taps",
                         [("square.dashed", "Where each side line of the key ends, then both ends of the free-throw line."),
                          ("circle", "The widest points of the rim, left and right."),
                          ("wand.and.stars", "The app moves your taps onto the painted lines. Check the green lines before recording.")]).tag(2)
                    permission.tag(3)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                if !typing {
                    HStack(spacing: 24) {
                        HStack(spacing: 8) {
                            ForEach(0..<4) { index in
                                Capsule()
                                    .fill(index == page ? Theme.accent : Theme.ink.opacity(0.18))
                                    .frame(width: index == page ? 20 : 8, height: 8)
                            }
                        }
                        .animation(.snappy, value: page)
                        .accessibilityElement()
                        .accessibilityLabel("Page \(page + 1) of 4")
                        Spacer()
                        Button(action: advance) { Text(actionTitle) }
                            .buttonStyle(PrimaryButtonStyle())
                            .frame(maxWidth: 260)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
            Button("Skip", action: onDone)
                .buttonStyle(SecondaryButtonStyle())
                .padding(.top, 8).padding(.trailing, 24)
        }
        .foregroundStyle(Theme.ink)
        .onChange(of: page) { typing = false }
    }

    private var actionTitle: String {
        if page < 3 { return "Continue" }
        return camera == .notDetermined ? "Allow camera" : "Get started"
    }

    private func advance() {
        if page < 3 {
            withAnimation { page += 1 }
        } else if camera == .notDetermined {
            Task {
                _ = await AVCaptureDevice.requestAccess(for: .video)
                onDone()
            }
        } else {
            onDone()
        }
    }

    private var welcome: some View {
        columns(symbol: "basketball.fill") {
            Text("Welcome to ShotVision").font(.largeTitle.bold()).minimumScaleFactor(0.7).lineLimit(2)
            if !typing {
                Text("It counts your makes and misses while you shoot. Everything stays on this phone.")
                    .foregroundStyle(Theme.secondary)
            }
            TextField("", text: $name, prompt: Text("Your first name").foregroundStyle(Theme.secondary))
                .textContentType(.givenName)
                .submitLabel(.continue)
                .focused($typing)
                .onSubmit(advance)
                .padding(.horizontal, 16)
                .frame(height: 48)
                .background(Theme.card, in: .capsule)
                .shadow(color: Theme.ink.opacity(0.07), radius: 10, y: 4)
                .frame(maxWidth: 320)
        }
    }

    private var permission: some View {
        columns(symbol: "camera.fill") {
            Text(camera == .authorized ? "You\u{2019}re set" : "Camera access").font(.largeTitle.bold())
            Text(cameraMessage).foregroundStyle(Theme.secondary)
        }
    }

    private var cameraMessage: String {
        switch camera {
        case .notDetermined: "ShotVision needs the camera to see your shots. Video never leaves this phone."
        case .authorized: "The camera is on. Start a session whenever you like."
        default: "Camera access is off. Turn it on in Settings, under ShotVision, before your first session."
        }
    }

    private func step(_ symbol: String, _ title: String, _ points: [(String, String)]) -> some View {
        columns(symbol: symbol) {
            Text(title).font(.largeTitle.bold())
            ForEach(points, id: \.1) { icon, text in
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Image(systemName: icon).foregroundStyle(Theme.accent).frame(width: 32, height: 32)
                        .background(Theme.card, in: .circle)
                    Text(text).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// Large symbol on the left, words on the right: the landscape form of a setup screen.
    private func columns(symbol: String,
                         @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 24) {
            Image(systemName: symbol)
                .font(.system(size: 80))
                .foregroundStyle(.white)
                .frame(maxWidth: 220, maxHeight: .infinity)
                .background(Theme.hero, in: .rect(cornerRadius: Theme.radius))
                .padding(.bottom, 8)
                .accessibilityHidden(true)
            // One scroll view, never two copies of the content: swapping copies when the
            // keyboard appears would destroy the focused text field and close it.
            ScrollView {
                VStack(alignment: .leading, spacing: 14, content: content)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center, for: .alignment)
        }
        .padding(.top, typing ? 0 : 52)
    }
}
