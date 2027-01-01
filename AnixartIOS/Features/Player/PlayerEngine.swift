import Foundation
import AVFoundation
import Combine

/// Движок плеера: AVPlayer по умолчанию, mpv с шейдерами Anime4K при включённом улучшении.
/// Если ссылки извлечь не удалось, отдаёт страницу источника во встроенное окно.
@MainActor
final class PlayerEngine: NSObject, ObservableObject {
    enum Phase: Equatable {
        case loading
        case playing
        case web(URL)
        case failed(String)
    }

    @Published var phase: Phase = .loading
    @Published var qualities: [PlayableQuality] = []
    @Published var selectedQuality: PlayableQuality?
    @Published var isPlaying = false
    @Published var isBuffering = true
    /// Позиция и длительность лежат отдельно: таймер каждые 0.25 с не перерисовывает весь экран.
    let progress = PlaybackProgress()
    var position: Double {
        get { progress.position }
        set { progress.position = newValue }
    }
    var duration: Double {
        get { progress.duration }
        set { progress.duration = newValue }
    }
    @Published var showControls = true
    @Published var speed: Float = 1
    @Published var pageURL: URL?

    let player = AVPlayer()

    enum Backend { case av, mpv }
    /// Куда выводится видео: обычный AVPlayer или mpv с шейдерами Anime4K.
    @Published var backend: Backend = .av
    /// Улучшение картинки: выкл, мягкий, сильный.
    @Published var enhance: PlayerEnhance = .off
    let mpvView = MPVVideoView()
    private var mpvTimer: Timer?
    private var mpvBroken = false
    private var mpvEnded = false
    private var mpvStart = Date()

    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var itemStatus: NSKeyValueObservation?
    private var bufferTask: DispatchWorkItem?
    private var attempted = Set<String>()
    private var headers: [String: String] = [:]
    private var loadToken = UUID()
    var onEnded: (() -> Void)?

    override init() {
        super.init()
        if let saved = UserDefaults.standard.object(forKey: "player.speed") as? Float, saved > 0 {
            speed = saved
        }
        if let e = PlayerEnhance(rawValue: UserDefaults.standard.integer(forKey: "player.enhance")) {
            enhance = e
        }
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] t in
            guard let self else { return }
            let sec = CMTimeGetSeconds(t)
            if sec.isFinite { self.position = sec }
            if let d = self.player.currentItem?.duration {
                let ds = CMTimeGetSeconds(d)
                if ds.isFinite && ds > 0 { self.duration = ds }
            }
        }
    }

    deinit {
        mpvTimer?.invalidate()
        if let t = timeObserver { player.removeTimeObserver(t) }
        if let e = endObserver { NotificationCenter.default.removeObserver(e) }
        bufferTask?.cancel()
    }

    // MARK: - Загрузка

    func reset() {
        bufferTask?.cancel()
        mpvTimer?.invalidate()
        mpvTimer = nil
        mpvEnded = false
        mpvView.stop()
        backend = .av
        itemStatus?.invalidate()
        endObserver.map { NotificationCenter.default.removeObserver($0) }
        endObserver = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        isPlaying = false
        isBuffering = true
        position = 0
        duration = 0
        qualities = []
        selectedQuality = nil
        attempted = []
    }

    func fail(_ text: String) {
        reset()
        phase = .failed(text)
    }

    func openWeb(_ url: URL) {
        reset()
        pageURL = url
        phase = .web(url)
    }

    /// Загружает серию: запрос ссылки -> извлечение потока -> воспроизведение.
    func load(pageURL url: URL, position episodePosition: Int, startAt saved: Double) async {
        let token = UUID()
        loadToken = token
        reset()
        pageURL = url
        phase = .loading
        do {
            let stream = try await StreamExtractor.prepare(pageURL: url, position: episodePosition)
            guard loadToken == token else { return }
            headers = stream.headers
            qualities = stream.qualities
            let preferred = UserDefaults.standard.integer(forKey: "player.height")
            let pick = stream.qualities.first(where: { $0.height == preferred })
                ?? stream.qualities.first(where: { $0.height <= 1080 })
                ?? stream.qualities[0]
            start(pick, at: saved)
        } catch {
            guard loadToken == token else { return }
            phase = .web(url)
        }
    }

    // MARK: - Воспроизведение

    func start(_ q: PlayableQuality, at time: Double) {
        if enhance != .off && !mpvBroken {
            startMPV(q, at: time)
        } else {
            startAV(q, at: time)
        }
    }

    /// Переключает улучшение картинки и перезапускает текущую серию на нужном движке.
    func setEnhance(_ e: PlayerEnhance) {
        guard e != enhance else { return }
        enhance = e
        UserDefaults.standard.set(e.rawValue, forKey: "player.enhance")
        mpvBroken = false
        if let q = selectedQuality, phase == .playing {
            start(q, at: position)
        }
    }

    private func startAV(_ q: PlayableQuality, at time: Double) {
        mpvTimer?.invalidate()
        mpvTimer = nil
        mpvView.stop()
        backend = .av
        selectedQuality = q
        attempted.insert(q.id)
        let asset = AVURLAsset(url: q.url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        itemStatus?.invalidate()
        isBuffering = true
        duration = 0
        position = time
        phase = .playing

        itemStatus = item.observe(\.status, options: [.new]) { [weak self] it, _ in
            Task { @MainActor in
                guard let self, self.selectedQuality == q else { return }
                if it.status == .readyToPlay {
                    self.bufferTask?.cancel()
                    self.isBuffering = false
                    if let d = self.player.currentItem?.duration {
                        let ds = CMTimeGetSeconds(d)
                        if ds.isFinite && ds > 0 { self.duration = ds }
                    }
                } else if it.status == .failed {
                    self.bufferTask?.cancel()
                    self.startFailed(q)
                }
            }
        }
        bufferTask?.cancel()
        let bt = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.selectedQuality == q, self.isBuffering else { return }
                self.startFailed(q)
            }
        }
        bufferTask = bt
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: bt)

        endObserver.map { NotificationCenter.default.removeObserver($0) }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isPlaying = false
                self.showControls = true
                self.onEnded?()
            }
        }

        player.replaceCurrentItem(with: item)
        if time > 0 {
            player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                Task { @MainActor in self?.play() }
            }
        } else {
            play()
        }
    }

    // MARK: - mpv и Anime4K

    private func startMPV(_ q: PlayableQuality, at time: Double) {
        bufferTask?.cancel()
        itemStatus?.invalidate()
        endObserver.map { NotificationCenter.default.removeObserver($0) }
        endObserver = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        selectedQuality = q
        attempted.insert(q.id)
        backend = .mpv
        mpvEnded = false
        isBuffering = true
        duration = 0
        position = time
        phase = .playing
        mpvStart = Date()
        mpvView.open(
            q.url,
            headers: headers,
            shaders: enhance.shaderPaths(),
            startAt: time,
            speed: speed
        )
        mpvView.setPaused(false)
        activateAudio()
        isPlaying = true
        mpvTimer?.invalidate()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollMPV() }
        }
        RunLoop.main.add(timer, forMode: .common)
        mpvTimer = timer

        let bt = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.selectedQuality == q, self.isBuffering, self.backend == .mpv else { return }
                self.mpvBroken = true
                self.startFailed(q)
            }
        }
        bufferTask = bt
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: bt)
    }

    private func pollMPV() {
        guard backend == .mpv, phase == .playing else { return }
        mpvView.drainEvents()
        if mpvView.framesDrawn == 0 && Date().timeIntervalSince(mpvStart) > 5 {
            mpvTimer?.invalidate()
            mpvTimer = nil
            isBuffering = false
            phase = .failed("mpv: " + mpvView.debugSummary)
            return
        }
        if mpvView.broken {
            mpvBroken = true
            if let q = selectedQuality { startFailed(q) }
            return
        }
        let pos = mpvView.position
        if pos.isFinite { position = pos }
        let d = mpvView.duration
        if d.isFinite && d > 0 { duration = d }
        if isBuffering && mpvView.trackLoaded && !mpvView.isPausedForCache {
            bufferTask?.cancel()
            isBuffering = false
        } else if !isBuffering && mpvView.isPausedForCache {
            isBuffering = true
        }
        if !mpvEnded && (mpvView.eofReached || (mpvView.isIdle && !mpvView.trackLoaded && (duration > 0 || pos > 0))) {
            mpvEnded = true
            isPlaying = false
            showControls = true
            onEnded?()
        }
    }

    private func startFailed(_ q: PlayableQuality) {
        isBuffering = false
        if backend == .mpv {
            // mpv не смог: тот же поток играем на AVPlayer, без шейдеров.
            startAV(q, at: position)
            return
        }
        if let alt = qualities.first(where: { !attempted.contains($0.id) }) {
            start(alt, at: position)
        } else {
            player.pause()
            isPlaying = false
            fail("Не удалось воспроизвести видео.")
        }
    }

    func pick(_ q: PlayableQuality) {
        guard q != selectedQuality else { return }
        UserDefaults.standard.set(q.height, forKey: "player.height")
        start(q, at: position)
    }

    func play() {
        activateAudio()
        if backend == .mpv {
            mpvView.setPaused(false)
            mpvView.setSpeed(speed)
        } else {
            player.playImmediately(atRate: speed)
        }
        isPlaying = true
    }

    /// Без категории playback AVPlayer молчит в беззвучном режиме и не играет в фоне.
    private func activateAudio() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }

    func pause() {
        if backend == .mpv {
            mpvView.setPaused(true)
        } else {
            player.pause()
        }
        isPlaying = false
        showControls = true
    }

    func togglePlay() {
        if isPlaying { pause() } else { play() }
    }

    func seek(to sec: Double) {
        let maxValue = duration > 0 ? duration : sec
        let target = max(0, min(sec, maxValue))
        position = target
        if backend == .mpv {
            mpvView.seek(to: target)
        } else {
            player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    func skip(_ delta: Double) {
        seek(to: position + delta)
    }

    func setSpeed(_ s: Float) {
        speed = s
        UserDefaults.standard.set(s, forKey: "player.speed")
        if backend == .mpv {
            mpvView.setSpeed(s)
        } else if isPlaying {
            player.rate = s
        }
    }

    // MARK: - Панель управления

    func toggleControls() {
        showControls.toggle()
    }
}

/// Отдельный наблюдаемый объект для ползунка и времени: слушает только полоса времени.
final class PlaybackProgress: ObservableObject {
    @Published var position: Double = 0
    @Published var duration: Double = 0
}
