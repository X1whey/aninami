import SwiftUI
import AVFoundation
import WebKit
import UIKit

/// Встроенный плеер Aninami: экстрактор ссылок, движок на AVPlayer и свой интерфейс.
/// Kodik и AniLibria дают только видео, кнопки, дизайн и качество наши.
struct PlayerView: View {
    let route: PlayerRoute

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: SettingsStore
    @StateObject private var engine = PlayerEngine()
    @State private var types: [ReleaseType] = []
    @State private var sources: [ReleaseSource] = []
    @State private var type: ReleaseType
    @State private var source: ReleaseSource
    @State private var episodes: [ReleaseEpisode]
    @State private var position: Int
    @State private var loadingKey = ""
    @State private var switchingText: String?
    @State private var showEpisodes = false
    @State private var dragging = false
    @State private var dragValue: Double = 0
    @State private var landscape = true
    @State private var watchedSent = Set<String>()

    private let api = AnixartAPI()
    private let history = HistoryStore.shared

    init(route: PlayerRoute) {
        self.route = route
        _type = State(initialValue: route.type)
        _source = State(initialValue: route.source)
        _episodes = State(initialValue: route.episodes)
        _position = State(initialValue: route.startPosition)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            content
            if engine.phase == .loading || switchingText != nil {
                loadingOverlay
            }
            if engine.phase == .playing {
                controls
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .task { await initialLoad() }
        .task { await trackProgress() }
        .onAppear {
            engine.onEnded = { Task { await handleEnded() } }
            OrientationLock.set(.landscapeRight)
            engine.scheduleHide()
        }
        .onDisappear {
            saveProgress()
            sendWatchedIfNeeded()
            engine.reset()
            OrientationLock.set(.portrait)
        }
        .sheet(isPresented: $showEpisodes) { episodeList }
    }

    // MARK: - Контент

    @ViewBuilder
    private var content: some View {
        switch engine.phase {
        case .web(let url):
            WebPlayerView(url: url)
                .ignoresSafeArea()
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 10) {
                        circleButton("xmark") { close() }
                        circleButton("arrow.clockwise") { Task { await reload(force: true) } }
                    }
                    .padding(.leading, 12)
                    .padding(.top, 8)
                }
        case .failed(let text):
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 30))
                    .foregroundStyle(Color.white.opacity(0.45))
                Text(text)
                    .font(.system(size: 14))
                    .foregroundStyle(Color.white.opacity(0.75))
                    .multilineTextAlignment(.center)
                HStack(spacing: 18) {
                    Button("Повторить") { Task { await reload(force: true) } }
                    if engine.pageURL != nil {
                        Button("Открыть в окне") {
                            if let u = engine.pageURL { engine.openWeb(u) }
                        }
                    }
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(settings.theme.accent)
                Button("Закрыть") { close() }
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(.horizontal, 32)
        default:
            PlayerSurface(player: engine.player)
                .ignoresSafeArea()
        }
    }

    private var loadingOverlay: some View {
        VStack(spacing: 12) {
            ProgressView().tint(.white)
            Text(switchingText ?? "Загрузка видео…")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
        }
    }

    // MARK: - Панель управления

    private var controls: some View {
        ZStack {
            Color.black.opacity(engine.showControls ? 0.28 : 0)
                .ignoresSafeArea()
                .onTapGesture { engine.toggleControls() }
            if engine.showControls {
                VStack(spacing: 0) {
                    topBar
                    Spacer()
                    centerButtons
                    Spacer()
                    bottomBar
                }
                .transition(.opacity)
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            circleButton("xmark") { close() }
            VStack(alignment: .leading, spacing: 1) {
                Text(route.release.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("\(type.name) · \(source.name) · \(episodeTitle)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
            Spacer()
            sourceMenu
            circleButton("list.bullet") { showEpisodes = true }
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }

    private var sourceMenu: some View {
        Menu {
            if !types.isEmpty {
                Section("Озвучка") {
                    ForEach(types) { t in
                        Button { Task { await switchType(t) } } label: {
                            Text(t.id == type.id ? "\(t.name) ✓" : t.name)
                        }
                    }
                }
            }
            if !sources.isEmpty {
                Section("Источник") {
                    ForEach(sources) { s in
                        Button { Task { await switchSource(s) } } label: {
                            Text(s.id == source.id ? "\(s.name) ✓" : s.name)
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "captions.bubble")
                    .font(.system(size: 12, weight: .semibold))
                Text(type.name)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color.white.opacity(0.16), in: Capsule())
        }
    }

    @ViewBuilder
    private var centerButtons: some View {
        if engine.isBuffering {
            ProgressView().tint(.white).scaleEffect(1.3)
        } else {
            HStack(spacing: 28) {
                Button { prev() } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(hasPrev ? .white : .white.opacity(0.3))
                        .frame(width: 48, height: 52)
                }
                .disabled(!hasPrev)

                Button { engine.skip(-10) } label: {
                    Image(systemName: "gobackward.10")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 54, height: 54)
                }

                Button { engine.togglePlay() } label: {
                    Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 72, height: 72)
                        .background(settings.theme.accent.opacity(0.92), in: Circle())
                }

                Button { engine.skip(10) } label: {
                    Image(systemName: "goforward.10")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 54, height: 54)
                }

                Button { next() } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(hasNext ? .white : .white.opacity(0.3))
                        .frame(width: 48, height: 52)
                }
                .disabled(!hasNext)
            }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Text(timeText(dragging ? dragValue : engine.position))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
                    .frame(width: 52, alignment: .leading)
                PlayerSlider(
                    value: dragging ? dragValue : engine.position,
                    maxValue: max(engine.duration, 1),
                    accent: settings.theme.accent,
                    onDragging: { v in
                        dragging = true
                        dragValue = v
                    },
                    onEnd: { v in
                        dragging = false
                        engine.seek(to: v)
                    }
                )
                Text(timeText(engine.duration))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 52, alignment: .trailing)
            }

            HStack(spacing: 10) {
                qualityMenu
                speedMenu
                Spacer()
                Button { toggleOrientation() } label: {
                    Image(systemName: landscape ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 38)
                        .background(Color.white.opacity(0.16), in: Capsule())
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }

    private var qualityMenu: some View {
        Menu {
            ForEach(engine.qualities) { q in
                Button { engine.pick(q) } label: {
                    Text(q == engine.selectedQuality ? "\(q.label) ✓" : q.label)
                }
            }
        } label: {
            pill("slider.horizontal.3", engine.selectedQuality?.label ?? "Качество")
        }
    }

    private var speedMenu: some View {
        Menu {
            ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 2], id: \.self) { s in
                Button { engine.setSpeed(s) } label: {
                    Text(speedLabel(s) + (engine.speed == s ? " ✓" : ""))
                }
            }
        } label: {
            pill("speedometer", speedLabel(engine.speed))
        }
    }

    private func pill(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
            Text(text)
                .font(.system(size: 13, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color.white.opacity(0.16), in: Capsule())
    }

    private func circleButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(Color.black.opacity(0.5), in: Circle())
        }
    }

    private var episodeList: some View {
        NavigationStack {
            List(episodes) { episode in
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
                        } else if episode.isWatched == true {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.5))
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

    // MARK: - Серии и подписи

    private var episodeTitle: String {
        episodes.first { $0.position == position }?.title ?? "Серия \(position)"
    }

    private var orderedPositions: [Int] {
        episodes.map { $0.position }.sorted()
    }

    private var prevPosition: Int? {
        orderedPositions.filter { $0 < position }.last
    }

    private var nextPosition: Int? {
        orderedPositions.first { $0 > position }
    }

    private var hasPrev: Bool { prevPosition != nil }
    private var hasNext: Bool { nextPosition != nil }

    private func speedLabel(_ s: Float) -> String {
        if s == Float(Int(s)) { return "\(Int(s))x" }
        return String(format: "%gx", s)
    }

    // MARK: - Загрузка

    private func initialLoad() async {
        Task {
            if let loaded = try? await api.types(releaseID: route.release.id) {
                types = loaded
            }
        }
        Task {
            if let loaded = try? await api.sources(releaseID: route.release.id, typeID: type.id) {
                sources = loaded
            }
        }
        await loadCurrent(force: true)
    }

    private func reload(force: Bool = false) async {
        loadingKey = ""
        await loadCurrent(force: force)
    }

    private func loadCurrent(force: Bool = false) async {
        let key = "\(type.id)-\(source.id)-\(position)"
        if !force, key == loadingKey { return }
        loadingKey = key
        let saved = history.progress(
            releaseID: route.release.id, typeID: type.id, sourceID: source.id, position: position
        ) ?? 0
        do {
            let target = try await api.target(
                releaseID: route.release.id, sourceID: source.id, position: position
            )
            guard key == loadingKey else { return }
            guard let raw = target.playableURLString, let url = URL(string: raw) else {
                engine.fail("Источник не вернул ссылку на видео.")
                return
            }
            await engine.load(pageURL: url, position: position, startAt: saved > 5 ? saved : 0)
        } catch {
            guard key == loadingKey else { return }
            engine.fail(error.localizedDescription)
        }
    }

    private func switchType(_ t: ReleaseType) async {
        guard t.id != type.id else { return }
        switchingText = "Загрузка озвучки…"
        do {
            let loadedSources = try await api.sources(releaseID: route.release.id, typeID: t.id)
            guard let firstSource = loadedSources.first else {
                switchingText = nil
                return
            }
            let loadedEpisodes = try await api.episodes(
                releaseID: route.release.id, typeID: t.id, sourceID: firstSource.id
            )
            let sorted = loadedEpisodes.sorted { $0.position < $1.position }
            switchingText = nil
            guard !sorted.isEmpty else { return }
            saveProgress()
            sendWatchedIfNeeded()
            sources = loadedSources
            type = t
            source = firstSource
            episodes = sorted
            if !sorted.contains(where: { $0.position == position }) {
                position = sorted[0].position
            }
            loadingKey = ""
            await loadCurrent(force: true)
        } catch {
            switchingText = nil
            engine.fail(error.localizedDescription)
        }
    }

    private func switchSource(_ s: ReleaseSource) async {
        guard s.id != source.id else { return }
        switchingText = "Загрузка источника…"
        do {
            let loaded = try await api.episodes(releaseID: route.release.id, typeID: type.id, sourceID: s.id)
            let sorted = loaded.sorted { $0.position < $1.position }
            switchingText = nil
            guard !sorted.isEmpty else { return }
            saveProgress()
            sendWatchedIfNeeded()
            source = s
            episodes = sorted
            if !sorted.contains(where: { $0.position == position }) {
                position = sorted[0].position
            }
            loadingKey = ""
            await loadCurrent(force: true)
        } catch {
            switchingText = nil
            engine.fail(error.localizedDescription)
        }
    }

    private func go(to newPosition: Int) {
        guard newPosition != position, episodes.contains(where: { $0.position == newPosition }) else { return }
        saveProgress()
        sendWatchedIfNeeded()
        position = newPosition
        loadingKey = ""
        Task { await loadCurrent(force: true) }
    }

    private func next() {
        if let p = nextPosition { go(to: p) }
    }

    private func prev() {
        if let p = prevPosition { go(to: p) }
    }

    private func handleEnded() async {
        sendWatchedIfNeeded(force: true)
        if let p = nextPosition {
            position = p
            loadingKey = ""
            await loadCurrent(force: true)
        }
    }

    // MARK: - Прогресс и просмотр

    private func trackProgress() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if Task.isCancelled { return }
            saveProgress()
            sendWatchedIfNeeded()
        }
    }

    private func saveProgress() {
        guard engine.phase == .playing, engine.duration > 0, engine.position > 0, engine.position.isFinite else { return }
        history.record(
            releaseID: route.release.id,
            title: route.release.title,
            poster: route.release.image,
            typeID: type.id,
            typeName: type.name,
            sourceID: source.id,
            sourceName: source.name,
            position: position,
            progress: engine.position,
            duration: engine.duration
        )
    }

    private func sendWatchedIfNeeded(force: Bool = false) {
        guard engine.phase == .playing, engine.duration > 0 else { return }
        let ratio = engine.position / engine.duration
        guard force || ratio >= 0.9 else { return }
        let key = "\(type.id)-\(source.id)-\(position)"
        guard !watchedSent.contains(key) else { return }
        watchedSent.insert(key)
        let releaseID = route.release.id
        let sourceID = source.id
        let pos = position
        Task { try? await api.markWatched(releaseID: releaseID, sourceID: sourceID, position: pos) }
    }

    // MARK: - Закрытие и поворот

    private func close() {
        saveProgress()
        sendWatchedIfNeeded()
        engine.reset()
        OrientationLock.set(.portrait)
        dismiss()
    }

    private func toggleOrientation() {
        landscape.toggle()
        OrientationLock.set(landscape ? .landscapeRight : .portrait)
        engine.scheduleHide()
    }
}
