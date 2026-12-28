import SwiftUI
import WebKit

struct VideosView: View {
    @State var topic: VideoTopic
    @State private var picks: VideoLibrary.Picks?
    @State private var playing: Video?

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(VideoTopic.allCases) { choice in
                            Button(choice.title) { topic = choice }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(choice == topic ? .white : Theme.ink)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .background(choice == topic ? Theme.ink : Theme.card, in: .capsule)
                                .accessibilityAddTraits(choice == topic ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .scrollIndicators(.hidden)
                if let picks {
                    ForEach(picks.videos) { video in
                        Button { playing = video } label: { row(video) }.buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    Text(picks.live ? "From YouTube search. Videos need internet." : "Hand-picked videos. Playing them needs internet.")
                        .font(.footnote).foregroundStyle(Theme.secondary)
                } else {
                    ProgressView().padding(.top, 60)
                }
            }
            .padding(.vertical, 8)
        }
        .background(Theme.ground.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
        .navigationTitle("Videos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.visible, for: .navigationBar)
        .task(id: topic) {
            picks = nil
            let found = await VideoLibrary.shared.picks(for: topic)
            if !Task.isCancelled { picks = found }
        }
        .sheet(item: $playing) { VideoPlayerSheet(video: $0) }
    }

    private func row(_ video: Video) -> some View {
        HStack(spacing: 14) {
            AsyncImage(url: video.thumbnail) { $0.resizable().scaledToFill() } placeholder: {
                Theme.ground.overlay { Image(systemName: "play.fill").foregroundStyle(Theme.secondary) }
            }
            .frame(width: 120, height: 68)
            .clipShape(.rect(cornerRadius: 12))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(video.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                Text(video.channel).font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
        .card(padding: 10)
        .accessibilityElement(children: .combine)
    }
}

private struct VideoPlayerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let video: Video

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                YouTubePlayer(id: video.id)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 16))
                Text(video.title).font(.headline)
                Text(video.channel).font(.subheadline).foregroundStyle(Theme.secondary)
                Spacer()
            }
            .padding(16)
            .background(Theme.ground.ignoresSafeArea())
            .foregroundStyle(Theme.ink)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// YouTube's own embedded player, as its terms require.
struct YouTubePlayer: UIViewRepresentable {
    let id: String

    /// YouTube refuses to play (error 153) unless the page says where it is from. This is a
    /// placeholder address, so nothing about the owner is sent.
    static let page = URL(string: "https://shot-tracker.example")!

    static func html(_ id: String) -> String {
        """
        <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>body{margin:0;background:#000}iframe{position:fixed;inset:0;width:100%;height:100%;border:0}</style>
        <iframe src="https://www.youtube-nocookie.com/embed/\(id)?playsinline=1&rel=0"
         referrerpolicy="strict-origin-when-cross-origin" allow="encrypted-media;picture-in-picture;fullscreen" allowfullscreen></iframe>
        """
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let settings = WKWebViewConfiguration()
        settings.allowsInlineMediaPlayback = true
        settings.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: settings)
        view.navigationDelegate = context.coordinator
        view.scrollView.isScrollEnabled = false
        view.isOpaque = false
        view.backgroundColor = .black
        view.loadHTMLString(Self.html(id), baseURL: Self.page)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        /// The page stays on the player; links out of it open in Safari or YouTube.
        func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard action.navigationType == .linkActivated, let url = action.request.url else { return .allow }
            await UIApplication.shared.open(url)
            return .cancel
        }
    }
}
