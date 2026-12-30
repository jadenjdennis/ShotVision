import SwiftData
import SwiftUI

/// The few strongest patterns, one line of evidence each.
struct InsightsView: View {
    @Query private var sessions: [SessionRecord]
    @AppStorage(ShootingHand.key) private var hand: ShootingHand?
    @State private var patterns: [Pattern] = []
    @State private var form: [FormPattern] = []
    @State private var formShots = 0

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
                        row(pattern.symbol, pattern.isWeakness, pattern.title, pattern.detail)
                    }
                    Text("From the shots the app detected in your last 10 sessions.")
                        .font(.footnote).foregroundStyle(Theme.secondary)
                        .padding(.top, 4)
                }
                if unread > 0 || formShots > 0 { formSection }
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
        .onChange(of: unread, initial: true) {
            let profile = PlayerProfile(records: sessions)
            (patterns, form, formShots) = (profile.patterns, profile.form, profile.formShots)
        }
    }

    /// Shots whose video has not been read for form yet.
    private var unread: Int {
        guard let hand else { return 0 }
        return sessions.reduce(0) { $0 + FormReader.pending($1, hand: hand).count }
    }

    private var formSection: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Text("Your form").font(.title3.bold())
                Text("Beta").font(.caption.bold())
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Theme.card, in: .capsule)
                Spacer()
            }
            .padding(.top, 12).padding(.horizontal, 6)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(Array(form.prefix(2).enumerated()), id: \.offset) { _, pattern in
                row(pattern.symbol, pattern.isWeakness, pattern.title,
                    pattern.detail + (pattern.isWeakness ? " \(pattern.cue)" : ""))
            }
            if form.isEmpty && formShots > 0 {
                row("figure.basketball", false, "Nothing stands out yet",
                    "Your knee and elbow bend look alike on makes and misses. More shots from the same spots will sharpen this.")
            }
            if unread > 0 {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Reading your videos: \(unread) shots to go. Keep the app open.")
                }
                .font(.footnote).foregroundStyle(Theme.secondary)
            }
            if formShots > 0 {
                Text("From the \(formShots) shots it could read clearly. Compares you only with yourself, at the same spot.")
                    .font(.footnote).foregroundStyle(Theme.secondary)
            }
        }
    }

    private func row(_ symbol: String, _ weak: Bool, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .foregroundStyle(weak ? Theme.miss : Theme.make)
                .frame(width: 44, height: 44)
                .background(Theme.ground, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .card(padding: 14)
        .accessibilityElement(children: .combine)
    }
}
