import SwiftData
import SwiftUI

/// The few strongest patterns, one line of evidence each.
struct InsightsView: View {
    @Query private var sessions: [SessionRecord]
    @State private var patterns: [Pattern] = []

    /// More than this reads as a report, not a nudge.
    private let shown = 4

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if patterns.isEmpty {
                    ContentUnavailableView("No clear patterns yet", systemImage: "chart.dots.scatter",
                                           description: Text("They show up once you have enough shots from the same spots."))
                        .padding(.top, 60)
                } else {
                    ForEach(Array(patterns.prefix(shown).enumerated()), id: \.offset) { _, pattern in
                        row(pattern)
                    }
                    Text("From the shots the app detected in your last 10 sessions.")
                        .font(.footnote).foregroundStyle(Theme.secondary)
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .scrollIndicators(.hidden)
        .background(Theme.ground.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
        .navigationTitle("Insights")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.visible, for: .navigationBar)
        .onAppear { patterns = Pattern.find(in: sessions) }
    }

    private func row(_ pattern: Pattern) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: pattern.symbol)
                .foregroundStyle(pattern.isWeakness ? Theme.miss : Theme.make)
                .frame(width: 44, height: 44)
                .background(Theme.ground, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(pattern.title).font(.headline)
                Text(pattern.detail).font(.subheadline).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .card(padding: 14)
        .accessibilityElement(children: .combine)
    }
}
