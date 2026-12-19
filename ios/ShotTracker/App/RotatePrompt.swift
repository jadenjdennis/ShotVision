import SwiftUI

/// Asks the player to turn the phone before the camera screens.
struct RotatePrompt: View {
    let onTurn: () -> Void
    let onCancel: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turned = false

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Button(action: onCancel) { CircleIcon(symbol: "xmark") }
                    .accessibilityLabel("Cancel")
                Spacer()
            }
            VStack(spacing: 24) {
                Image(systemName: "iphone.gen3")
                    .font(.system(size: 96, weight: .light))
                    .rotationEffect(.degrees(turned || reduceMotion ? -90 : 0))
                    .accessibilityHidden(true)
                Text("Turn your phone sideways").font(.title.bold())
                Text("Point the top of the phone to your left, then prop it up.")
                    .opacity(0.85)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.hero, in: .rect(cornerRadius: Theme.radius))
            // For rotation lock, or a phone already lying on its side.
            Button("Rotate for me", action: onTurn).buttonStyle(PrimaryButtonStyle())
        }
        .padding(20)
        .background(Theme.ground.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).delay(0.4).repeatForever()) { turned = true }
        }
    }
}
