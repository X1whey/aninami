import SwiftUI
import AVKit
import WebKit

/// Встроенный плеер. Сейчас: AVPlayer для прямых ссылок, WKWebView для
/// iframe-источников (Kodik). Полноценный mpv-движок подключается отдельно.
struct PlayerView: View {
    let route: PlayerRoute

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: SettingsStore
    @State private var position: Int
    @State private var target: EpisodeTarget?
    @State private var isLoading = true
    @State private var errorText: String?
    @State private var player: AVPlayer?
    @State private var showEpisodes = false

    private let api = AnixartAPI()
    private let history = HistoryStore.shared

    init(route: PlayerRoute) {
        self.route = route
        _position = State(initialValue: route.startPosition)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            content
        }
        .overlay(alignment: .top) { topBar }
        .overlay(alignment: .bottom) { bottomBar }
        .task(id: position) { await load() }
        .task(id: position) { await trackProgress() }
        .sheet(isPresented: $showEpisodes) {
            episodeList
        }
        .statusBarHidden(true)
    }

    @ViewBuilder
    private var content: some View {
        if isLoading {
            ProgressView().tint(settings.theme.accent)
        } else if let errorText {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 30))
                    .foregroundStyle(Color.white.opacity(0.45))
                Text(errorText)
                    .font(.system(size: 14))
                    .foregroundStyle(Color.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                Button("Повторить") { Task { await load(force: true) } }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(settings.theme.accent)
            }
            .padding(.horizontal, 32)
        } else if let target, let raw = target.playableURLString, let url = URL(string: raw) {
            if target.iframe == true {
                WebPlayerView(url: url)
            } else if let player {
                VideoPlayer(player: player)
                    .ignoresSafeArea()
                    .onAppear { player.play() }
            }
        } else {
            Text("Источник не вернул ссылку на видео.")
                .font(.system(size: 14))
                .foregroundStyle(Color.white.opacity(0.7))
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                saveProgress()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Color.black.opacity(0.5), in: Circle())
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(route.release.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("\(route.type.name) · \(route.source.name) · \(currentEpisodeTitle)")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
            Spacer()
            Button {
                showEpisodes = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Color.black.opacity(0.5), in: Circle())
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Button {
                go(to: position - 1)
            } label: {
                Label("Предыдущая", systemImage: "backward.end.fill")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 18))
            }
            .disabled(!route.episodes.contains(where: { $0.position == position - 1 }))

            if (target?.iframe ?? false) {
                Text("Серия \(position)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
            }

            Spacer()

            Button {
                go(to: position + 1)
            } label: {
                Label("Следующая", systemImage: "forward.end.fill")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 18))
            }
            .disabled(!route.episodes.contains(where: { $0.position == position + 1 }))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(Color.black.opacity(0.45))
    }

    private var currentEpisodeTitle: String {
        route.episodes.first { $0.position == position }?.title ?? "Серия \(position)"
    }

    private var episodeList: some View {
        NavigationStack {
            List(route.episodes) { episode in
                Button {
                    showEpisodes = false
                    go(to: episode.position)
                } label: {
                    HStack {
                        Text(episode.title)
                            .foregroundStyle(Color.white)
                        Spacer()
                        if episode.position == position {
                            Image(systemName: "play.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(settings.theme.accent)
                        }
                    }
                }
                .listRowBackground(Color.white.opacity(0.08))
            }
            .scrollContentBackground(.hidden)
            .background(Color.black)
            .navigationTitle("Серии")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Закрыть") { showEpisodes = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func go(to newPosition: Int) {
        guard route.episodes.contains(where: { $0.position == newPosition }) else { return }
        saveProgress()
        player?.pause()
        player = nil
        target = nil
        isLoading = true
        errorText = nil
        position = newPosition
    }

    private func load(force: Bool = false) async {
        if !force, target != nil, isLoading == false { return }
        isLoading = true
        errorText = nil
        player?.pause()
        player = nil
        target = nil
        do {
            let resolved = try await api.target(
                releaseID: route.release.id, sourceID: route.source.id, position: position
            )
            target = resolved
            if resolved.iframe != true, let raw = resolved.playableURLString, let url = URL(string: raw) {
                let item = AVPlayerItem(url: url)
                let avPlayer = AVPlayer(playerItem: item)
                let saved = history.progress(
                    releaseID: route.release.id, typeID: route.type.id,
                    sourceID: route.source.id, position: position
                )
                if let saved, saved > 5 {
                    await avPlayer.seek(to: CMTime(seconds: saved, preferredTimescale: 600))
                }
                player = avPlayer
            }
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }

    private func trackProgress() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if Task.isCancelled { return }
            saveProgress()
        }
    }

    private func saveProgress() {
        guard let player else { return }
        let seconds = player.currentTime().seconds
        guard seconds.isFinite, seconds >= 0 else { return }
        var duration = 0.0
        if let itemDuration = player.currentItem?.duration.seconds, itemDuration.isFinite {
            duration = itemDuration
        }
        history.record(
            releaseID: route.release.id,
            title: route.release.title,
            poster: route.release.image,
            typeID: route.type.id,
            typeName: route.type.name,
            sourceID: route.source.id,
            sourceName: route.source.name,
            position: position,
            progress: seconds,
            duration: duration
        )
    }
}

/// Загрузка iframe-плеера провайдера внутри приложения.
struct WebPlayerView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.isScrollEnabled = false
        view.load(URLRequest(url: url))
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
