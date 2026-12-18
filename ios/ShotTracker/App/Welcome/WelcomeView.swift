import Charts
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
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            HStack(alignment: .top, spacing: 40) {
                VStack(alignment: .leading, spacing: 16) {
                    Text(greeting)
                        .font(.largeTitle.bold())
                        .minimumScaleFactor(0.7)
                        .lineLimit(2)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\u{201C}\(quote.text)\u{201D}").font(.title3)
                        Text("\(quote.player) · \(quote.source)")
                            .font(.footnote).foregroundStyle(WelcomeStyle.secondary)
                    }
                    Spacer(minLength: 0)
                    Button("Start shooting", action: onShoot).buttonStyle(PrimaryButtonStyle())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                numbers
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.top, 44)  // clears the close button
            }
            .padding(.vertical, 20)
            .padding(.horizontal, 24)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .background(WelcomeStyle.surface, in: .circle)
            }
            .padding(.top, 12).padding(.trailing, 24)
            .accessibilityLabel("Close")
        }
        .foregroundStyle(.white)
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
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(percentage)%").font(.system(size: 56, weight: .bold)).monospacedDigit()
                    if let change = insights.change, change != 0 {
                        Label("\(abs(change)) pts", systemImage: change > 0 ? "arrow.up.right" : "arrow.down.right")
                            .font(.headline)
                            .foregroundStyle(change > 0 ? WelcomeStyle.green : .orange)
                            .accessibilityLabel("\(change > 0 ? "Up" : "Down") \(abs(change)) points on your recent average")
                    }
                }
                Text("\(last.makes) of \(last.attempts) on \(date.formatted(.dateTime.month().day()))")
                    .foregroundStyle(WelcomeStyle.secondary)
                if insights.trend.count > 1 {
                    chart
                }
                if let best = insights.bestZone {
                    Divider()
                    LabeledContent("Best zone: \(best.zone.title)") {
                        Text("\(best.stats.percentage!)%").bold().monospacedDigit()
                            .foregroundStyle(WelcomeStyle.green)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "basketball.fill").font(.largeTitle).foregroundStyle(.orange)
                Text("No shots yet").font(.title2.bold())
                Text("After your first session, your percentage, trend and best zone show up here.")
                    .foregroundStyle(WelcomeStyle.secondary)
            }
        }
    }

    private var chart: some View {
        Chart(Array(insights.trend.enumerated()), id: \.offset) { index, value in
            LineMark(x: .value("Session", index), y: .value("Percentage", value))
                .foregroundStyle(WelcomeStyle.green)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            if index == insights.trend.count - 1 {
                PointMark(x: .value("Session", index), y: .value("Percentage", value))
                    .foregroundStyle(WelcomeStyle.green)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: .automatic(includesZero: false))
        .frame(minHeight: 40, maxHeight: 90)
        .accessibilityLabel("Percentage over your last \(insights.trend.count) sessions")
    }
}
