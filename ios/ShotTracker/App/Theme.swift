import Charts
import SwiftUI

/// Off-white ground, soft white cards, black pill actions, one warm accent, and a
/// teal-to-mint hero. From the references the product owner chose.
enum Theme {
    static let ground = Color(red: 0.949, green: 0.953, blue: 0.945)
    static let card = Color.white
    static let ink = Color(red: 0.055, green: 0.078, blue: 0.086)
    static let secondary = Color(red: 0.345, green: 0.388, blue: 0.400)
    static let accent = Color(red: 0.937, green: 0.392, blue: 0.098)
    static let make = Color(red: 0.047, green: 0.475, blue: 0.337)
    static let miss = Color(red: 0.745, green: 0.235, blue: 0.157)
    static let teal = Color(red: 0.047, green: 0.208, blue: 0.239)

    /// Dark enough at the top and left for white text.
    static let hero = LinearGradient(
        colors: [teal, Color(red: 0.114, green: 0.349, blue: 0.365),
                 Color(red: 0.463, green: 0.671, blue: 0.627)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    static let radius = 24.0
}

extension View {
    /// A raised white surface.
    func card(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .background(Theme.card, in: .rect(cornerRadius: Theme.radius))
            .shadow(color: Theme.ink.opacity(0.07), radius: 14, y: 6)
    }
}

/// The one main action on a screen.
struct PrimaryButtonStyle: ButtonStyle {
    var tint = Theme.ink

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(tint, in: .capsule)
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// White pill for everything else.
struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(configuration.role == .destructive ? Theme.miss : Theme.ink)
            .padding(.horizontal, 20)
            .frame(minHeight: 48)
            .background(Theme.card, in: .capsule)
            .shadow(color: Theme.ink.opacity(0.08), radius: 10, y: 4)
            .opacity(configuration.isPressed || !enabled ? 0.55 : 1)
    }
}

struct CircleIcon: View {
    let symbol: String
    var fill = Theme.card
    var tint = Theme.ink

    var body: some View {
        Image(systemName: symbol)
            .font(.headline)
            .foregroundStyle(tint)
            .frame(width: 44, height: 44)
            .background(fill, in: .circle)
            .shadow(color: Theme.ink.opacity(0.08), radius: 8, y: 3)
    }
}

/// A very large percentage with a quieter percent sign.
struct BigPercentage: View {
    let value: Int?
    var size = 64.0

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(value.map(String.init) ?? "–").font(.system(size: size, weight: .bold)).tracking(-1.5)
            Text("%").font(.system(size: size * 0.45, weight: .semibold)).opacity(0.55)
        }
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(value.map { "\($0) percent" } ?? "No percentage yet")
    }
}

/// One bar per session, the newest picked out.
struct SessionBars: View {
    let values: [Int]
    var bar = Theme.ink.opacity(0.14)
    var latest = Theme.accent

    var body: some View {
        Chart(Array(values.enumerated()), id: \.offset) { index, value in
            BarMark(x: .value("Session", String(index)), y: .value("Percentage", max(value, 2)),
                    width: .ratio(0.7))
                .foregroundStyle(index == values.count - 1 ? latest : bar)
                .cornerRadius(5)
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: 0...max(values.max() ?? 1, 1))
        .accessibilityLabel("Percentage over your last \(values.count) sessions")
    }
}
