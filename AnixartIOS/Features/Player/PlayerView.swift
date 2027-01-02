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
    @StateObject private var pip = PiPController()
    @State private var type: ReleaseType
    @State private var source: ReleaseSource
    @State private var episodes: [ReleaseEpisode]
    @State private var position: Int
    @State private var loadingKey = ""
    @State private var fillMode: VideoFillMode = .fit
    @State private var showEpisodes = false
    @State private var watchedSent = Set<String>()
    @State private var haptic = 0
    @State private var seekFlash: String?
    @State private var flashTask: Task<Void, Never>?
    @State private var pauseBadge: String?
    @State private var badgeTask: Task<Void, Never>?

    // Тапы по бокам: одиночный открывает меню, быстрый второй и серия перематывают сразу.
    @State private var sideTapTime = Date.distantPast
    @State private var sideTapZone = 0
    @State private var sideBoostUntil = Date.distantPast
    @State private var sideBoostZone = 0
    @State private var seekAccum = 0

    // Конец серии: отсчёт до следующей и повтор последней.
    @State private var nextCountdown: Int?
    @State private var countdownTask: Task<Void, Never>?
    @State private var showReplay = false

    // Подсказки: долгая буферизация и название серии в начале.
    @State private var slowBuffering = false
    @State private var bufferTask: Task<Void, Never>?
    @State private var episodeToast: String?
    @State private var toastTask: Task<Void, Never>?
    @State private var hideTask: Task<Void, Never>?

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
                if engine.isSeeking {
                    seekingOverlay
                } else if engine.isBuffering {
                    bufferingOverlay
                }
                controls
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .sensoryFeedback(.impact(weight: .light), trigger: haptic)
        .onChange(of: engine.phase) { _, newPhase in
            if newPhase == .playing { OrientationLock.set(.landscape) }
        }
        .onChange(of: engine.isBuffering) { _, buffering in
            bufferTask?.cancel()
            if buffering {
                slowBuffering = false
                bufferTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard !Task.isCancelled else { return }
                    if engine.isBuffering { slowBuffering = true }
                }
            } else {
                slowBuffering = false
            }
        }
        .onChange(of: engine.showControls) { _, shown in
            if shown { scheduleHide() } else { hideTask?.cancel() }
        }
        .onChange(of: engine.isPlaying) { _, playing in
            if playing { scheduleHide() } else { hideTask?.cancel() }
        }
        .task { await initialLoad() }
        .task { await trackProgress() }
        .onAppear {
            engine.onEnded = { Task { await handleEnded() } }
            OrientationLock.set(.landscape)
        }
        .onDisappear {
            flashTask?.cancel()
            badgeTask?.cancel()
            countdownTask?.cancel()
            toastTask?.cancel()
            bufferTask?.cancel()
            hideTask?.cancel()
            pip.stop()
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
            PlayerSurface(
                player: engine.player,
                mode: fillMode,
                onLayer: { layer in pip.attach(layer: layer) }
            )
            .ignoresSafeArea()
        }
    }

    private var loadingOverlay: some View {
        ZStack {
            PlayerSpinnerBadge(softWhite: softWhite)
            Text("Загрузка видео…")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(softWhite.opacity(0.85))
                .offset(y: 38)
        }
    }

    /// Во время перемотки закрываем старый кадр чёрным экраном с крутилкой.
    private var seekingOverlay: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            PlayerSpinnerBadge(softWhite: softWhite)
        }
        .transition(.opacity)
        .animation(.easeOut(duration: 0.12), value: engine.isSeeking)
    }

    private var bufferingOverlay: some View {
        ZStack {
            PlayerSpinnerBadge(softWhite: softWhite)
            if slowBuffering {
                Text("Буферизация…")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(softWhite.opacity(0.85))
                    .offset(y: 38)
                    .transition(.opacity)
            }
        }
        .transition(.opacity)
        .animation(.easeOut(duration: 0.2), value: engine.isBuffering)
        .animation(.easeOut(duration: 0.2), value: slowBuffering)
    }

    // MARK: - Панель управления

    /// Слой управления растянут на весь физический экран.
    /// Верх идёт до краёв экрана, низ держит безопасную зону по бокам и 8 pt от нижнего края.
    private var controls: some View {
        GeometryReader { geo in
            let ins = geo.safeAreaInsets
            let fullW = geo.size.width + ins.leading + ins.trailing
            let fullH = geo.size.height + ins.top + ins.bottom
            ZStack {
                HStack(spacing: 0) {
                    Color.clear
                        .frame(width: fullW * 0.33, height: fullH)
                        .contentShape(Rectangle())
                        .gesture(SpatialTapGesture().onEnded { _ in sideTap(-1) })
                    Color.clear
                        .frame(height: fullH)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 1) { centerTap() }
                    Color.clear
                        .frame(width: fullW * 0.33, height: fullH)
                        .contentShape(Rectangle())
                        .gesture(SpatialTapGesture().onEnded { _ in sideTap(1) })
                }
                .frame(width: fullW, height: fullH)

                if engine.showControls {
                    scrim
                        .frame(width: fullW, height: fullH)
                        .allowsHitTesting(false)
                    VStack(spacing: 0) {
                        topBar
                            .padding(.top, ins.top + 6)
                            .padding(.leading, 5)
                            .padding(.trailing, 5)
                        Spacer(minLength: 0)
                        bottomPanel
                            .padding(.leading, 5)
                            .padding(.trailing, 5)
                    }
                    .frame(width: fullW, height: fullH)
                    .transition(.opacity)
                }
                if let seekFlash {
                    Text(seekFlash)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(softWhite)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .glassCapsule(tint: nil, interactive: false)
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                        .allowsHitTesting(false)
                }
                if let pauseBadge {
                    Image(systemName: pauseBadge)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(softWhite)
                        .frame(width: 44, height: 44)
                        .glassCapsule(tint: nil, interactive: false)
                        .transition(.opacity.combined(with: .scale(scale: 0.86)))
                        .allowsHitTesting(false)
                }
                if let n = nextCountdown {
                    VStack(spacing: 10) {
                        Text("Следующая серия через \(n)")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(softWhite)
                        Button {
                            cancelCountdown()
                        } label: {
                            Text("Отмена")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(softWhite)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .glassCapsule(tint: nil, interactive: true)
                        }
                        .buttonStyle(PlayerPressStyle())
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .glassCapsule(tint: nil, interactive: false)
                }
                if showReplay {
                    VStack(spacing: 10) {
                        Text("Серия закончилась")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(softWhite)
                        Button {
                            replay()
                        } label: {
                            Text("Смотреть с начала")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(softWhite)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .glassCapsule(tint: nil, interactive: true)
                        }
                        .buttonStyle(PlayerPressStyle())
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .glassCapsule(tint: nil, interactive: false)
                }
                if let episodeToast {
                    VStack {
                        Text(episodeToast)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(softWhite)
                            .lineLimit(1)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .glassCapsule(tint: nil, interactive: false)
                            .padding(.top, ins.top + 58)
                        Spacer(minLength: 0)
                    }
                    .frame(width: fullW, height: fullH)
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
            .frame(width: fullW, height: fullH)
            .offset(x: -ins.leading, y: -ins.top)
            .animation(.easeOut(duration: 0.18), value: engine.showControls)
            .animation(.snappy(duration: 0.2), value: seekFlash)
            .animation(.snappy(duration: 0.22), value: pauseBadge)
            .animation(.easeOut(duration: 0.2), value: nextCountdown)
            .animation(.easeOut(duration: 0.2), value: showReplay)
            .animation(.easeOut(duration: 0.2), value: episodeToast)
        }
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
    }

    // MARK: - Тапы

    private func sideTap(_ side: Int) {
        let now = Date()
        if sideBoostUntil > now && sideBoostZone == side {
            skipStep(side)
            return
        }
        if sideTapZone == side && now.timeIntervalSince(sideTapTime) < 0.32 {
            sideTapTime = now
            skipStep(side)
            return
        }
        sideTapZone = side
        sideTapTime = now
        haptic += 1
        engine.toggleControls()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        guard engine.showControls, engine.isPlaying else { return }
        hideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            if engine.showControls, engine.isPlaying { engine.showControls = false }
        }
    }

    private func skipStep(_ side: Int) {
        let now = Date()
        if !(sideBoostUntil > now && sideBoostZone == side) {
            seekAccum = 0
        }
        sideBoostZone = side
        sideBoostUntil = now.addingTimeInterval(1.5)
        sideTapTime = now
        seekAccum += 10
        engine.skip(Double(side) * 10)
        flashTask?.cancel()
        let text = side < 0 ? "−\(seekAccum) с" : "+\(seekAccum) с"
        seekFlash = text
        haptic += 1
        scheduleHide()
        flashTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            seekFlash = nil
        }
    }

    private func centerTap() {
        haptic += 1
        engine.togglePlay()
        let symbol = engine.isPlaying ? "pause.fill" : "play.fill"
        badgeTask?.cancel()
        pauseBadge = symbol
        haptic += 1
        scheduleHide()
        badgeTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            pauseBadge = nil
        }
    }

    // MARK: - Верх

    private var topBar: some View {
        HStack(alignment: .center, spacing: 6) {
            backButton
            VStack(alignment: .leading, spacing: 2) {
                Text(route.release.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(softWhite)
                    .lineLimit(1)
                Text("\(type.name) · \(source.name) · \(episodeTitle)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(softWhite.opacity(0.72))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            qualityButton
            settingsButton
            fillButton
            if pip.isSupported {
                pipButton
            }
        }
    }

    private var backButton: some View {
        Button {
            haptic += 1
            close()
        } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(softWhite)
                .frame(width: 44, height: 44)
                .glassCapsule(tint: nil, interactive: true)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
    }

    private var qualityButton: some View {
        Menu {
            ForEach(engine.qualities) { q in
                Button {
                    haptic += 1
                    engine.pick(q)
                } label: {
                    Text(q == engine.selectedQuality ? "\(q.label) ✓" : q.label)
                }
            }
        } label: {
            Text(engine.selectedQuality?.label ?? "HD")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(softWhite)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 4)
                .frame(width: 44, height: 44)
                .glassCapsule(tint: nil, interactive: true)
                .contentShape(Rectangle())
        }
    }

    private var settingsButton: some View {
        Menu {
            Section("Скорость воспроизведения") {
                ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 2], id: \.self) { s in
                    Button {
                        haptic += 1
                        engine.setSpeed(s)
                    } label: {
                        Text(speedLabel(s) + (engine.speed == s ? " ✓" : ""))
                    }
                }
            }
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(softWhite)
                .frame(width: 44, height: 44)
                .glassCapsule(tint: nil, interactive: true)
                .contentShape(Rectangle())
        }
    }

    private var fillButton: some View {
        Button {
            haptic += 1
            fillMode = fillMode.next
        } label: {
            Image(systemName: fillMode.icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(softWhite)
                .frame(width: 44, height: 44)
                .glassCapsule(tint: nil, interactive: true)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
    }

    private var pipButton: some View {
        Button {
            haptic += 1
            pip.toggle()
        } label: {
            Image(systemName: pip.isActive ? "pip.exit" : "pip.enter")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(softWhite)
                .frame(width: 44, height: 44)
                .glassCapsule(tint: nil, interactive: true)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
    }

    // MARK: - Низ

    private var bottomPanel: some View {
        VStack(spacing: 8) {
            PlayerTimeBar(
                progress: engine.progress,
                softWhite: softWhite,
                onSeek: { v in engine.seek(to: v) },
                onPreview: { v, done in engine.preview(at: v, completion: done) }
            )

            HStack(spacing: 0) {
                pauseButton
                Spacer(minLength: 0)
                episodesPill
            }
        }
        .padding(.bottom, 8)
    }

    private var pauseButton: some View {
        Button {
            haptic += 1
            engine.togglePlay()
        } label: {
            Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(softWhite)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .glassCapsule(tint: nil, interactive: true)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
    }

    private var episodesPill: some View {
        HStack(spacing: 0) {
            Button {
                haptic += 1
                showEpisodes = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(softWhite)
                    .frame(width: 62, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PlayerPressStyle())

            Rectangle()
                .fill(softWhite.opacity(0.2))
                .frame(width: 1, height: 18)

            Button {
                haptic += 1
                next()
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(hasNext ? softWhite : softWhite.opacity(0.3))
                    .frame(width: 62, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PlayerPressStyle())
            .disabled(!hasNext)
        }
        .glassCapsule(tint: nil, interactive: true)
    }

    // MARK: - Серии и подписи

    private var episodeTitle: String {
        if let ep = episodes.first(where: { $0.position == position }) {
            return offlineEpisodeTitle(position: ep.position, name: ep.name)
        }
        return "Серия \(position)"
    }

    private var orderedPositions: [Int] {
        episodes.map { $0.position }.sorted()
    }

    private var nextPosition: Int? {
        orderedPositions.first { $0 > position }
    }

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
        cancelCountdown()
        showReplay = false
        let saved = history.progress(
            releaseID: route.release.id, typeID: type.id, sourceID: source.id, position: position
        ) ?? 0
        if let local = OfflineStore.shared.localURL(
            releaseID: route.release.id, typeID: type.id, sourceID: source.id, position: position
        ) {
            engine.load(localURL: local, startAt: saved > 5 ? saved : 0)
            showEpisodeToast(episodeTitle)
            return
        }
        do {
            if source.id == AnimelibAPI.sourceID {
                guard let epID = animelibEpisodeID else {
                    engine.fail("Animelib не вернул серию.")
                    return
                }
                prefetchNextStream()
                await engine.load(animelibEpisodeID: epID, startAt: saved > 5 ? saved : 0, preferredTeam: type.name)
                guard key == loadingKey else { return }
                showEpisodeToast(episodeTitle)
                return
            }
            let target = try await api.target(
                releaseID: route.release.id, sourceID: source.id, position: position
            )
            guard key == loadingKey else { return }
            guard let raw = target.playableURLString, let url = URL(string: raw) else {
                engine.fail("Источник не вернул ссылку на видео.")
                return
            }
            await engine.load(pageURL: url, position: position, startAt: saved > 5 ? saved : 0)
            showEpisodeToast(episodeTitle)
        } catch {
            guard key == loadingKey else { return }
            engine.fail(error.localizedDescription)
        }
    }

    /// Заранее готовит ссылку следующей серии, чтобы она запускалась сразу.
    private func prefetchNextStream() {
        guard let nextPos = nextPosition,
              let raw = episodes.first(where: { $0.position == nextPos })?.url,
              let nextID = Int(raw.components(separatedBy: "/").last ?? "") else { return }
        let team = type.name
        Task.detached(priority: .utility) {
            _ = try? await AnimelibAPI.stream(episodeID: nextID, preferredTeam: team)
        }
    }

    private var animelibEpisodeID: Int? {
        guard let raw = episodes.first(where: { $0.position == position })?.url else { return nil }
        return Int(raw.components(separatedBy: "/").last ?? "")
    }

    private func showEpisodeToast(_ text: String) {
        toastTask?.cancel()
        episodeToast = text
        toastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            episodeToast = nil
        }
    }

    private func go(to newPosition: Int) {
        guard newPosition != position, episodes.contains(where: { $0.position == newPosition }) else { return }
        cancelCountdown()
        showReplay = false
        saveProgress()
        sendWatchedIfNeeded()
        position = newPosition
        loadingKey = ""
        Task { await loadCurrent(force: true) }
    }

    private func next() {
        if let p = nextPosition { go(to: p) }
    }

    private func handleEnded() async {
        sendWatchedIfNeeded(force: true)
        if nextPosition != nil {
            startCountdown()
        } else {
            showReplay = true
        }
    }

    private func startCountdown() {
        countdownTask?.cancel()
        nextCountdown = 3
        countdownTask = Task { @MainActor in
            for n in [3, 2, 1] {
                nextCountdown = n
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
            }
            nextCountdown = nil
            next()
        }
    }

    private func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        nextCountdown = nil
    }

    private func replay() {
        showReplay = false
        engine.seek(to: 0)
        if !engine.isPlaying { engine.togglePlay() }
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
        if source.id == AnimelibAPI.sourceID { return }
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

/// Общий счётчик запросов кадра: старый ответ не перебьёт новый.
private final class PreviewGate {
    var token = 0
}

/// Полоса времени: ползунок, две подписи и превью кадра при перетаскивании.
private struct PlayerTimeBar: View {
    @ObservedObject var progress: PlaybackProgress
    let softWhite: Color
    let onSeek: (Double) -> Void
    let onPreview: (Double, @escaping (UIImage?) -> Void) -> Void
    @State private var dragging = false
    @State private var dragValue: Double = 0
    @State private var previewImage: UIImage?
    @State private var previewAt: Double = 0
    @State private var lastPreviewTime = Date.distantPast
    @State private var previewGate = PreviewGate()

    var body: some View {
        HStack(spacing: 8) {
            Text(timeText(dragging ? dragValue : progress.position))
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(softWhite)
                .frame(width: 54, alignment: .leading)
            GeometryReader { geo in
                let w = geo.size.width
                let maxV = max(progress.duration, 1)
                let shown = dragging ? dragValue : progress.position
                PlayerSlider(
                    value: shown,
                    maxValue: maxV,
                    accent: softWhite,
                    onDragging: { v in
                        let now = Date()
                        let wasDragging = dragging
                        dragging = true
                        dragValue = v
                        previewAt = v
                        // Первый кадр сразу, дальше примерно раз в секунду.
                        guard !wasDragging || now.timeIntervalSince(lastPreviewTime) >= 0.8 else { return }
                        lastPreviewTime = now
                        previewGate.token += 1
                        let token = previewGate.token
                        onPreview(v) { image in
                            guard token == previewGate.token, let image else { return }
                            previewImage = image
                        }
                    },
                    onEnd: { v in
                        dragging = false
                        lastPreviewTime = .distantPast
                        previewGate.token += 1
                        onSeek(v)
                    }
                )
                .overlay(alignment: .topLeading) {
                    if dragging {
                        previewBubble(width: w, shown: shown, maxValue: maxV)
                    }
                }
            }
            .frame(height: 44)
            Text(timeText(progress.duration))
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(softWhite.opacity(0.75))
                .frame(width: 54, alignment: .trailing)
        }
    }

    /// Плашка превью: не участвует в раскладке полосы, поэтому ползунок стоит на месте.
    @ViewBuilder
    private func previewBubble(width w: CGFloat, shown: Double, maxValue maxV: Double) -> some View {
        let iw: CGFloat = 156
        let ih: CGFloat = 88
        let cw: CGFloat = iw + 8
        let x = min(max(0, CGFloat(shown / maxV) * w - cw / 2), max(0, w - cw))
        VStack(spacing: 3) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.12))
                if let image = previewImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: iw, height: ih)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    ProgressView().tint(.white.opacity(0.8))
                }
            }
            .frame(width: iw, height: ih)
            Text(timeText(previewAt))
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .glassCapsule(tint: Color.black.opacity(0.45), interactive: false)
        }
        .padding(4)
        .frame(width: cw)
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .offset(x: x, y: -(ih + 44))
        .allowsHitTesting(false)
    }
}

/// Одинаковый кружок-индикатор для загрузки, перемотки и буферизации.
struct PlayerSpinnerBadge: View {
    let softWhite: Color

    var body: some View {
        ProgressView()
            .tint(softWhite)
            .frame(width: 44, height: 44)
            .glassCapsule(tint: nil, interactive: false)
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
