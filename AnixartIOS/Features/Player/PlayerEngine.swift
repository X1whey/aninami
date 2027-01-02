import Foundation
import AVFoundation
import Combine
import UIKit

/// Движок плеера: AVPlayer со своим интерфейсом.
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
    /// Идёт перемотка: на экране чёрный слой с крутилкой, чтобы не висел старый кадр.
    @Published var isSeeking = false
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

    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var itemStatus: NSKeyValueObservation?
    private var bufferTask: DispatchWorkItem?
    private var attempted = Set<String>()
    private var headers: [String: String] = [:]
    private var loadToken = UUID()
    private var proxyPort: UInt16?
    private var lastErrorText = ""
    private var timeControlObserver: NSKeyValueObservation?
    private var seekTarget: Double?
    private var seekToken = 0
    /// Генератор кадров для превью над ползунком: один на текущее видео.
    private var previewGenerator: AVAssetImageGenerator?
    private weak var previewGeneratorAsset: AVAsset?
    var onEnded: (() -> Void)?

    override init() {
        super.init()
        if let saved = UserDefaults.standard.object(forKey: "player.speed") as? Float, saved > 0 {
            speed = saved
        }
        timeControlObserver = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in
                guard let self, self.phase == .playing, self.isPlaying else { return }
                self.isBuffering = self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate
            }
        }
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] t in
            guard let self else { return }
            let sec = CMTimeGetSeconds(t)
            // Пока идёт наша серия скипов, позицию ведём сами, таймер её не перебивает.
            if sec.isFinite, self.seekTarget == nil { self.position = sec }
            if let d = self.player.currentItem?.duration {
                let ds = CMTimeGetSeconds(d)
                if ds.isFinite && ds > 0 { self.duration = ds }
            }
        }
    }

    deinit {
        if let t = timeObserver { player.removeTimeObserver(t) }
        if let e = endObserver { NotificationCenter.default.removeObserver(e) }
        bufferTask?.cancel()
    }

    // MARK: - Загрузка

    func reset() {
        bufferTask?.cancel()
        itemStatus?.invalidate()
        endObserver.map { NotificationCenter.default.removeObserver($0) }
        endObserver = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        isPlaying = false
        isBuffering = true
        isSeeking = false
        seekTarget = nil
        seekToken += 1
        position = 0
        duration = 0
        qualities = []
        selectedQuality = nil
        attempted = []
        lastErrorText = ""
        previewGenerator?.cancelAllCGImageGeneration()
        previewGenerator = nil
        previewGeneratorAsset = nil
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

    /// Загружает скачанную серию прямо из памяти телефона, без сети.
    func load(localURL url: URL, startAt saved: Double) {
        let token = UUID()
        loadToken = token
        reset()
        pageURL = nil
        proxyPort = nil
        headers = [:]
        let quality = PlayableQuality(id: "local", height: 0, url: url)
        qualities = [quality]
        phase = .loading
        start(quality, at: saved)
    }

    /// Загружает серию из плеера Animelib (прямые mp4, качество до 4К).
    func load(animelibEpisodeID: Int, startAt saved: Double, preferredTeam: String? = nil) async {
        let token = UUID()
        loadToken = token
        reset()
        pageURL = nil
        phase = .loading
        let port = await LocalMediaProxy.shared.start()
        proxyPort = port
        guard loadToken == token else { return }
        guard port != nil else {
            phase = .failed("Не удалось запустить локальный прокси для видео.")
            return
        }
        do {
            let stream = try await AnimelibAPI.stream(episodeID: animelibEpisodeID, preferredTeam: preferredTeam)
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
            phase = .failed(error.localizedDescription)
        }
    }

    // MARK: - Воспроизведение

    func start(_ q: PlayableQuality, at time: Double) {
        startPlayback(q, at: time)
    }

    private func startPlayback(_ q: PlayableQuality, at time: Double) {
        selectedQuality = q
        attempted.insert(q.id)
        let asset: AVURLAsset
        if q.url.isFileURL {
            asset = AVURLAsset(url: q.url)
        } else if let port = proxyPort, let proxied = LocalMediaProxy.url(for: q.url, port: port) {
            asset = AVURLAsset(url: proxied)
        } else {
            asset = AVURLAsset(url: q.url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        }
        let item = AVPlayerItem(asset: asset)
        itemStatus?.invalidate()
        isBuffering = true
        isSeeking = false
        duration = 0
        seekTarget = nil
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
                    self.lastErrorText = it.error?.localizedDescription ?? ""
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: bt)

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
            let tolerance = CMTime(seconds: 0.5, preferredTimescale: 600)
            player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak self] _ in
                Task { @MainActor in self?.play() }
            }
        } else {
            play()
        }
    }

    private func startFailed(_ q: PlayableQuality) {
        isBuffering = false
        if let alt = qualities.first(where: { !attempted.contains($0.id) }) {
            start(alt, at: position)
        } else {
            player.pause()
            isPlaying = false
            let detail = lastErrorText.isEmpty ? "" : "\n\(lastErrorText)"
            fail("Не удалось воспроизвести видео.\(detail)")
        }
    }

    func pick(_ q: PlayableQuality) {
        guard q != selectedQuality else { return }
        UserDefaults.standard.set(q.height, forKey: "player.height")
        start(q, at: position)
    }

    func play() {
        activateAudio()
        player.playImmediately(atRate: speed)
        isPlaying = true
    }

    /// Без категории playback AVPlayer молчит в беззвучном режиме и не играет в фоне.
    private func activateAudio() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }

    func pause() {
        player.pause()
        isPlaying = false
        showControls = true
    }

    func togglePlay() {
        if isPlaying { pause() } else { play() }
    }

    func seek(to sec: Double) {
        let maxValue = duration > 0 ? duration : sec
        let target = max(0, min(sec, maxValue))
        seekTarget = target
        position = target
        launchSeek(to: target)
    }

    /// Быстрые скипы: цель считается от последней цели, старые перемотки отменяются.
    func skip(_ delta: Double) {
        seek(to: (seekTarget ?? position) + delta)
    }

    private func launchSeek(to target: Double) {
        seekToken += 1
        let token = seekToken
        let resume = isPlaying
        // Скачанный файл перематываем точно, сетевому хватает ближайшего ключевого кадра.
        let local = (player.currentItem?.asset as? AVURLAsset)?.url.isFileURL == true
        // Чёрный экран только для сети: скачанный файл перематывается мгновенно.
        isSeeking = !local
        if resume { player.pause() }
        player.currentItem?.cancelPendingSeeks()
        let tol = local ? 0.0 : 0.4
        let time = CMTime(seconds: target, preferredTimescale: 600)
        let tolerance = CMTime(seconds: tol, preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.seekToken == token else { return }
                self.finishSeek(resume: resume)
            }
        }
        // Если система не прислала окончание перемотки, через две секунды возвращаем обычный ход времени.
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard let self, self.seekToken == token, self.seekTarget != nil else { return }
            self.finishSeek(resume: resume)
        }
    }

    private func finishSeek(resume: Bool) {
        seekTarget = nil
        isSeeking = false
        if let d = player.currentItem?.duration {
            let ds = CMTimeGetSeconds(d)
            if ds.isFinite && ds > 0 { duration = ds }
        }
        if resume, phase == .playing {
            player.playImmediately(atRate: speed)
        }
    }

    /// Кадр видео на заданном времени для превью над ползунком.
    /// Асинхронный генератор Apple: работает и для скачанного файла, и для сетевого потока.
    func preview(at seconds: Double, completion: @escaping (UIImage?) -> Void) {
        guard let asset = player.currentItem?.asset else { completion(nil); return }
        let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        let gen: AVAssetImageGenerator
        if let g = previewGenerator, previewGeneratorAsset === asset {
            gen = g
        } else {
            let g = AVAssetImageGenerator(asset: asset)
            g.appliesPreferredTrackTransform = true
            // Мягкий допуск: кадр берётся даже там, где рядом нет ключевого кадра.
            let tol = CMTime(seconds: 1.0, preferredTimescale: 600)
            g.requestedTimeToleranceBefore = tol
            g.requestedTimeToleranceAfter = tol
            g.maximumSize = CGSize(width: 320, height: 180)
            previewGenerator?.cancelAllCGImageGeneration()
            previewGenerator = g
            previewGeneratorAsset = asset
            gen = g
        }
        gen.cancelAllCGImageGeneration()
        gen.generateCGImageAsynchronously(for: time) { cg, _, _ in
            let image = cg.map { UIImage(cgImage: $0) }
            DispatchQueue.main.async { completion(image) }
        }
    }

    func setSpeed(_ s: Float) {
        speed = s
        UserDefaults.standard.set(s, forKey: "player.speed")
        if isPlaying {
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
