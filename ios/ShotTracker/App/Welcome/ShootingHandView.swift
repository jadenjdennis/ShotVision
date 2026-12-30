import SwiftUI

enum ShootingHand: String {
    case right, left
    static let key = "shootingHand"
}

/// Asked once, after the first-run guide. Body tracking cannot tell reliably which arm shoots.
struct ShootingHandView: View {
    let onChoose: (ShootingHand) -> Void

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "hand.raised.fill").font(.system(size: 64)).foregroundStyle(Theme.accent)
                .accessibilityHidden(true)
            VStack(spacing: 8) {
                Text("Which hand do you shoot with?").font(.largeTitle.bold())
                Text("So ShotVision follows your shooting arm when it looks at your form. You can change this by replaying the guide.")
                    .foregroundStyle(Theme.secondary)
            }
            .multilineTextAlignment(.center)
            Spacer()
            HStack(spacing: 12) {
                Button("Left") { onChoose(.left) }
                Button("Right") { onChoose(.right) }
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.ground.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
    }
}
