import SwiftUI

/// The first-run guide and welcome screen: black, large type, one green for numbers,
/// one white full-width action.
enum WelcomeStyle {
    static let green = Color(red: 0.16, green: 0.84, blue: 0.36)
    static let secondary = Color(white: 0.66)
    static let surface = Color(white: 0.11)
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(.white, in: .capsule)
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}
