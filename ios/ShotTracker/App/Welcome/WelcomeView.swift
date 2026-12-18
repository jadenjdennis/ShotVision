import SwiftUI

/// Shown each time the app is launched. One tap from shooting, one tap from gone.
struct WelcomeView: View {
    let name: String
    let insights: Insights
    let onShoot: () -> Void
    let onClose: () -> Void

    @State private var quote = Quote.all.randomElement()!
    @State private var drag = 0.0

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Text(greeting)
                    .font(.largeTitle.bold())
                    .minimumScaleFactor(0.7)
                    .lineLimit(2)
                Spacer(minLength: 0)
                Text("\u{201C}\(quote.text)\u{201D}").font(.title3.weight(.medium))
                    .minimumScaleFactor(0.8)
                Text("\(quote.player) · \(quote.source)")
                    .font(.footnote).opacity(0.85)
            }
            .foregroundStyle(.white)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(Theme.hero, in: .rect(cornerRadius: Theme.radius))

            VStack(spacing: 12) {
                HStack {
                    Spacer()
                    Button(action: onClose) { CircleIcon(symbol: "xmark") }
                        .accessibilityLabel("Close")
                }
                numbers
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .card()
                Button("Start shooting", action: onShoot).buttonStyle(PrimaryButtonStyle())
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 20)
        .background(Theme.ground.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
        .offset(y: drag)
        .gesture(DragGesture()
            .onChanged { drag = max($0.translation.height, 0) }
            .onEnded { value in
                if value.translation.height > 80 { onClose() } else { withAnimation(.snappy) { drag = 0 } }
            })
        .accessibilityAction(.escape, onClose)
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: .now)
        let time = hour < 4 || hour >= 17 ? "Good evening" : hour < 12 ? "Good morning" : "Good afternoon"
        return name.isEmpty ? "\(time)." : "\(time), \(name)."
    }

    @ViewBuilder private var numbers: some View {
        if let last = insights.last, let percentage = last.percentage, let date = insights.lastDate {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    BigPercentage(value: percentage, size: 52)
                    if let change = insights.change, change != 0 {
                        Label("\(abs(change)) pts", systemImage: change > 0 ? "arrow.up.right" : "arrow.down.right")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(change > 0 ? Theme.make : Theme.miss)
                            .accessibilityLabel("\(change > 0 ? "Up" : "Down") \(abs(change)) points on your recent average")
                    }
                }
                Text("\(last.makes) of \(last.attempts) on \(date.formatted(.dateTime.month().day()))")
                    .font(.subheadline).foregroundStyle(Theme.secondary)
                if insights.trend.count > 1 {
                    SessionBars(values: insights.trend).frame(minHeight: 24, maxHeight: .infinity)
                }
                if let best = insights.bestZone {
                    LabeledContent("Best zone: \(best.zone.title)") {
                        Text("\(best.stats.percentage!)%").bold().monospacedDigit()
                            .foregroundStyle(Theme.ink)
                    }
                    .font(.subheadline)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "basketball.fill").font(.largeTitle).foregroundStyle(Theme.accent)
                Text("No shots yet").font(.title2.bold())
                Text("After your first session, your percentage, trend and best zone show up here.")
                    .foregroundStyle(Theme.secondary)
            }
        }
    }
}
