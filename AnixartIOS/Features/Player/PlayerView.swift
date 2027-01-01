import SwiftUI
import AVFoundation
import WebKit
import UIKit

/// Встроенный плеер Aninami: экстрактор ссылок, движок на AVPlayer и свой интерфейс.
/// Kodik и AniLibria дают только видео, кнопки, дизайн и качество наши.
/// Озвучка и источник выбираются на странице релиза, серии можно листать и здесь.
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
    @State private var fillMode: VideoFillMode = .fit
    @State private var showEpisodes = false
    @State private var watchedSent = Set<String>()
    @State private var haptic = 0
    @State private var seekFlash: String?
    @State private var seekBoostUntil: Date?
    @State private var seekBoostSide = 0
    @State private var flashTask: Task<Void, Never>?

    private let api = AnixartAPI()
    private let history = HistoryStore.shared

    /// Мягкий белый, не #FFFFFF: на амоледе меньше выгорает и не режет глаза ночью.
    private let softWhite = Color(red: 0.894, green: 0.894, blue: 0.906)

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
        .onChange(of: engine.phase) { _, newPhase in
            if newPhase == .playing { OrientationLock.set(.landscapeRight) }
        }
        .task { await initialLoad() }
        .task { await trackProgress() }
        .onAppear {
            engine.onEnded = { Task { await handleEnded() } }
            OrientationLock.set(.landscapeRight)
        }
        .onDisappear {
            flashTask?.cancel()
            saveProgress()
            sendWatchedIfNeeded()
            engine.reset()
            releaseAudio()
            OrientationLock.set(.portrait)
        }
        .sheet(isPresented: $showEpisodes) {
            PlayerEpisodesSheet(
                episodes: episodes,
                current: position,
                onPick: { p in
                    showEpisodes = false
                    go(to: p)
                },
                onClose: { showEpisodes = false }
            )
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
                        GlassIconButton(systemName: "chevron.left", size: 44) { close() }
                        GlassIconButton(systemName: "arrow.clockwise", size: 44) { Task { await reload(force: true) } }
                    }
                    .padding(.leading, 14)
                    .padding(.top, 10)
                }
        case .failed(let text):
            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 30))
                    .foregroundStyle(softWhite.opacity(0.45))
                Text(text)
                    .font(.system(size: 14))
                    .foregroundStyle(softWhite.opacity(0.75))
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
                .foregroundStyle(softWhite)
                Button("Закрыть") { close() }
                    .font(.system(size: 14))
                    .foregroundStyle(softWhite.opacity(0.6))
            }
            .padding(.horizontal, 32)
        default:
            PlayerSurface(player: engine.player, mode: fillMode)
                .ignoresSafeArea()
        }
    }

    private var loadingOverlay: some View {
        VStack(spacing: 12) {
            ProgressView().tint(softWhite)
            Text("Загрузка видео…")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(softWhite.opacity(0.85))
        }
    }

    private var bufferingOverlay: some View {
        ProgressView()
            .tint(softWhite)
            .scaleEffect(1.25)
            .frame(width: 64, height: 64)
            .glassCapsule(tint: nil, interactive: false)
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
            .animation(.easeOut(duration: 0.2), value: engine.isBuffering)
    }

    // MARK: - Панель управления

    /// Вся панель живёт в безопасной зоне, а отступы и размеры считаются от размера экрана.
    private var controls: some View {
        GeometryReader { geo in
            let s = metrics(for: geo.size)
            let padL = geo.safeAreaInsets.leading + 10 * s
            let padR = geo.safeAreaInsets.trailing + 10 * s
            ZStack {
                Rectangle()
                    .fill(Color.black.opacity(0.001))
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2, coordinateSpace: .local) { loc in
                        doubleTap(loc, width: geo.size.width)
                    }
                    .onTapGesture(count: 1, coordinateSpace: .local) { loc in
                        singleTap(loc, width: geo.size.width)
                    }
                if engine.showControls {
                    scrim
                    VStack(spacing: 0) {
                        topBar(s)
                        Spacer()
                        if !engine.isBuffering {
                            centerRow(s)
                        }
                        Spacer()
                        bottomPanel(padL: padL, padR: padR, s: s)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.985)))
                }
                if let seekFlash {
                    Text(seekFlash)
                        .font(.system(size: 15 * s, weight: .bold))
                        .foregroundStyle(softWhite)
                        .padding(.horizontal, 18 * s)
                        .padding(.vertical, 10 * s)
                        .glassCapsule(tint: nil, interactive: false)
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
            .animation(.spring(response: 0.34, dampingFraction: 0.86), value: engine.showControls)
            .animation(.snappy(duration: 0.2), value: seekFlash)
        }
    }

    /// Коэффициент масштаба от размера экрана: 1 на iPhone 13 Pro в ландшафте.
    private func metrics(for size: CGSize) -> CGFloat {
        let k = min(size.height / 340, size.width / 720)
        return min(max(k, 0.84), 1.3)
    }

    /// Мягкое затемнение сверху и снизу, чтобы текст и иконки читались на любом видео.
    private var scrim: some View {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(0.5), location: 0),
                .init(color: .clear, location: 0.24),
                .init(color: .clear, location: 0.58),
                .init(color: .black.opacity(0.62), location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    // MARK: - Тапы

    private func zone(_ x: CGFloat, width: CGFloat) -> Int {
        if x < width * 0.33 { return -1 }
        if x > width * 0.67 { return 1 }
        return 0
    }

    private func doubleTap(_ loc: CGPoint, width: CGFloat) {
        let z = zone(loc.x, width: width)
        if z == 0 {
            haptic += 1
            engine.togglePlay()
            return
        }
        seek(z)
    }

    private func singleTap(_ loc: CGPoint, width: CGFloat) {
        if let until = seekBoostUntil, until > Date(), seekBoostSide != 0, zone(loc.x, width: width) == seekBoostSide {
            seek(seekBoostSide)
        } else {
            engine.toggleControls()
        }
    }

    private func seek(_ side: Int) {
        haptic += 1
        engine.skip(Double(side) * 10)
        seekBoostSide = side
        seekBoostUntil = Date().addingTimeInterval(1.6)
        flashTask?.cancel()
        let text = side < 0 ? "−10 с" : "+10 с"
        seekFlash = text
        flashTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            seekFlash = nil
        }
    }

    // MARK: - Верх

    private func topBar(_ s: CGFloat) -> some View {
        HStack(alignment: .center, spacing: 12 * s) {
            glassIcon("chevron.left", size: 44 * s, iconSize: 16 * s) { close() }
            VStack(alignment: .leading, spacing: 2 * s) {
                Text(route.release.title)
                    .font(.system(size: 15 * s, weight: .semibold))
                    .foregroundStyle(softWhite)
                    .lineLimit(1)
                Text("\(type.name) · \(source.name) · \(episodeTitle)")
                    .font(.system(size: 12 * s, weight: .medium))
                    .foregroundStyle(softWhite.opacity(0.72))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            qualityButton(s)
            speedButton(s)
            fillButton(s)
        }
        .padding(.horizontal, 10 * s)
        .padding(.top, 8 * s)
    }

    private func glassIcon(_ icon: String, size: CGFloat, iconSize: CGFloat, action: @escaping () -> Void) -> some View {
        Button {
            haptic += 1
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(softWhite)
                .frame(width: size, height: size)
                .glassCapsule(tint: nil, interactive: true)
        }
        .buttonStyle(PlayerPressStyle())
    }

    private func qualityButton(_ s: CGFloat) -> some View {
        Menu {
            ForEach(engine.qualities) { q in
                Button { engine.pick(q) } label: {
                    Text(q == engine.selectedQuality ? "\(q.label) ✓" : q.label)
                }
            }
        } label: {
            Text(engine.selectedQuality?.label ?? "HD")
                .font(.system(size: 11 * s, weight: .bold))
                .foregroundStyle(softWhite)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 4)
                .frame(width: 44 * s, height: 44 * s)
                .glassCapsule(tint: nil, interactive: true)
        }
    }

    private func speedButton(_ s: CGFloat) -> some View {
        Menu {
            ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 2], id: \.self) { v in
                Button { engine.setSpeed(v) } label: {
                    Text(speedLabel(v) + (engine.speed == v ? " ✓" : ""))
                }
            }
        } label: {
            Text(speedLabel(engine.speed))
                .font(.system(size: 11 * s, weight: .bold))
                .foregroundStyle(softWhite)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 4)
                .frame(width: 44 * s, height: 44 * s)
                .glassCapsule(tint: nil, interactive: true)
        }
    }

    private func fillButton(_ s: CGFloat) -> some View {
        Button {
            haptic += 1
            fillMode = fillMode.next
        } label: {
            Image(systemName: fillMode.icon)
                .font(.system(size: 15 * s, weight: .bold))
                .foregroundStyle(softWhite)
                .frame(width: 44 * s, height: 44 * s)
                .glassCapsule(tint: nil, interactive: true)
        }
        .buttonStyle(PlayerPressStyle())
    }

    // MARK: - Центр

    private func centerRow(_ s: CGFloat) -> some View {
        HStack(spacing: 24 * s) {
            roundControl("backward.end.fill", size: 56 * s, iconSize: 20 * s, enabled: hasPrev) { prev() }
            Button {
                haptic += 1
                engine.togglePlay()
            } label: {
                Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 28 * s, weight: .bold))
                    .foregroundStyle(softWhite)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 80 * s, height: 80 * s)
                    .glassCapsule(tint: nil, interactive: true)
            }
            .buttonStyle(PlayerPressStyle())
            roundControl("forward.end.fill", size: 56 * s, iconSize: 20 * s, enabled: hasNext) { next() }
        }
    }

    private func roundControl(_ icon: String, size: CGFloat, iconSize: CGFloat, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            haptic += 1
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(enabled ? softWhite : softWhite.opacity(0.3))
                .frame(width: size, height: size)
                .glassCapsule(tint: nil, interactive: enabled)
                .contentShape(Circle())
        }
        .buttonStyle(PlayerPressStyle())
        .disabled(!enabled)
    }

    // MARK: - Низ

    private func bottomPanel(padL: CGFloat, padR: CGFloat, s: CGFloat) -> some View {
        VStack(spacing: 8 * s) {
            HStack(spacing: 8 * s) {
                Text(timeText(dragging ? dragValue : engine.position))
                    .font(.system(size: 12 * s, weight: .semibold).monospacedDigit())
                    .foregroundStyle(softWhite)
                    .fixedSize()
                Spacer(minLength: 0)
                Text(timeText(engine.duration))
                    .font(.system(size: 12 * s, weight: .semibold).monospacedDigit())
                    .foregroundStyle(softWhite.opacity(0.75))
                    .fixedSize()
            }
            .padding(.leading, padL)
            .padding(.trailing, padR)

            PlayerSlider(
                value: dragging ? dragValue : engine.position,
                maxValue: max(engine.duration, 1),
                accent: softWhite,
                onDragging: { v in
                    dragging = true
                    dragValue = v
                },
                onEnd: { v in
                    dragging = false
                    engine.seek(to: v)
                }
            )

            HStack(spacing: 0) {
                Spacer(minLength: 0)
                episodesPill(s)
                    .padding(.trailing, padR)
            }
        }
        .padding(.bottom, 8 * s)
        .ignoresSafeArea(.container, edges: .horizontal)
    }

    private func episodesPill(_ s: CGFloat) -> some View {
        HStack(spacing: 0) {
            Button {
                haptic += 1
                showEpisodes = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 16 * s, weight: .semibold))
                    .foregroundStyle(softWhite)
                    .frame(width: 62 * s, height: 40 * s)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PlayerPressStyle())

            Rectangle()
                .fill(softWhite.opacity(0.2))
                .frame(width: 1, height: 18 * s)

            Button {
                haptic += 1
                next()
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 16 * s, weight: .semibold))
                    .foregroundStyle(hasNext ? softWhite : softWhite.opacity(0.3))
                    .frame(width: 62 * s, height: 40 * s)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PlayerPressStyle())
            .disabled(!hasNext)
        }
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

    private func speedLabel(_ v: Float) -> String {
        if v == Float(Int(v)) { return "\(Int(v))x" }
        return String(format: "%gx", v)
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

    // MARK: - Закрытие

    private func close() {
        saveProgress()
        sendWatchedIfNeeded()
        engine.reset()
        releaseAudio()
        OrientationLock.set(.portrait)
        dismiss()
    }
}

/// Нажатие мягко сжимает кнопку.
struct PlayerPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.7), value: configuration.isPressed)
    }
}
