import SwiftUI
import AVFoundation
import WebKit
import UIKit

/// Встроенный плеер Aninami: экстрактор ссылок, движок на AVPlayer и свой интерфейс.
/// Kodik и AniLibria дают только видео, кнопки, дизайн и качество наши.
/// Озвучка, источник и серии выбираются на странице релиза до кнопки воспроизведения.
struct PlayerView: View {
    let route: PlayerRoute

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: SettingsStore
    @StateObject private var engine = PlayerEngine()
    @State private var type: ReleaseType
    @State private var source: ReleaseSource
    @State private var episodes: [ReleaseEpisode]
    @State private var position: Int
    @State private var loadingKey = ""
    @State private var dragging = false
    @State private var dragValue: Double = 0
    @State private var landscape = false
    @State private var watchedSent = Set<String>()
    @State private var haptic = 0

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
            if engine.phase == .loading {
                loadingOverlay
            }
            if engine.phase == .playing {
                if engine.isBuffering {
                    bufferingOverlay
                }
                controls
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .sensoryFeedback(.impact(weight: .light), trigger: haptic)
        .task { await initialLoad() }
        .task { await trackProgress() }
        .onAppear {
            engine.onEnded = { Task { await handleEnded() } }
            OrientationLock.set(.portrait)
        }
        .onDisappear {
            saveProgress()
            sendWatchedIfNeeded()
            engine.reset()
            releaseAudio()
            OrientationLock.set(.portrait)
        }
    }

    private func releaseAudio() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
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
                        GlassIconButton(systemName: "xmark", size: 40) { close() }
                        GlassIconButton(systemName: "arrow.clockwise", size: 40) { Task { await reload(force: true) } }
                    }
                    .padding(.leading, 14)
                    .padding(.top, 8)
                }
        case .failed(let text):
            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 30))
                    .foregroundStyle(Color.white.opacity(0.45))
                Text(text)
                    .font(.system(size: 14))
                    .foregroundStyle(Color.white.opacity(0.75))
                    .multilineTextAlignment(.center)
                HStack(spacing: 12) {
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
            Text("Загрузка видео…")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
        }
    }

    private var bufferingOverlay: some View {
        ProgressView()
            .tint(.white)
            .scaleEffect(1.25)
            .frame(width: 64, height: 64)
            .glassSurface(cornerRadius: 32, interactive: false)
    }

    // MARK: - Панель управления

    private var controls: some View {
        ZStack {
            Rectangle()
                .fill(Color.black.opacity(engine.showControls ? 0.22 : 0.001))
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    haptic += 1
                    engine.togglePlay()
                }
                .onTapGesture { engine.toggleControls() }
            if engine.showControls {
                VStack(spacing: 0) {
                    topBar
                    Spacer()
                    bottomPanel
                }
                .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.28), value: engine.showControls)
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            GlassIconButton(systemName: "xmark", size: 40) { close() }
            VStack(alignment: .leading, spacing: 1) {
                Text(route.release.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("\(type.name) · \(source.name) · \(episodeTitle)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassCapsule(tint: nil, interactive: false)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
    }

    private var bottomPanel: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                Text(timeText(dragging ? dragValue : engine.position))
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(width: 46, alignment: .leading)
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
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 46, alignment: .trailing)
            }

            HStack(spacing: 0) {
                Spacer(minLength: 0)
                transport("backward.end.fill", size: 20, enabled: hasPrev) { prev() }
                Spacer(minLength: 0)
                transport("gobackward.10", size: 26, enabled: true) { engine.skip(-10) }
                Spacer(minLength: 0)
                playButton
                Spacer(minLength: 0)
                transport("goforward.10", size: 26, enabled: true) { engine.skip(10) }
                Spacer(minLength: 0)
                transport("forward.end.fill", size: 20, enabled: hasNext) { next() }
                Spacer(minLength: 0)
            }

            HStack(spacing: 10) {
                qualityMenu
                speedMenu
                Spacer(minLength: 0)
                Button {
                    haptic += 1
                    toggleOrientation()
                } label: {
                    Image(systemName: landscape ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 34)
                        .glassCapsule(tint: nil, interactive: true)
                }
                .buttonStyle(PlayerPressStyle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .glassSurface(cornerRadius: 30, interactive: false)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func transport(_ icon: String, size: CGFloat, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            haptic += 1
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(enabled ? Color.white : Color.white.opacity(0.28))
                .frame(width: 46, height: 46)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
        .disabled(!enabled)
    }

    private var playButton: some View {
        Button {
            haptic += 1
            engine.togglePlay()
        } label: {
            Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 64, height: 64)
                .background(
                    LinearGradient(
                        colors: [settings.theme.accent, settings.theme.accent2],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    in: Circle()
                )
                .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                .shadow(color: settings.theme.accent.opacity(0.45), radius: 12, y: 4)
        }
        .buttonStyle(PlayerPressStyle())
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
        .padding(.vertical, 8)
        .glassCapsule(tint: nil, interactive: true)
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
        releaseAudio()
        OrientationLock.set(.portrait)
        dismiss()
    }

    private func toggleOrientation() {
        landscape.toggle()
        OrientationLock.set(landscape ? .landscapeRight : .portrait)
    }
}

/// Нажатие слегка уменьшает кнопку.
struct PlayerPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}
