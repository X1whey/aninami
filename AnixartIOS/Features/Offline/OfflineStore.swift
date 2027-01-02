import Foundation
import Combine

/// Скачанная серия: где лежит файл и к какому релизу, озвучке и источнику он относится.
struct OfflineItem: Codable, Identifiable, Hashable {
    let releaseID: Int
    let typeID: Int
    let typeName: String
    let typeIsSubtitles: Bool
    let sourceID: Int
    let sourceName: String
    let position: Int
    let title: String?
    let fileName: String
    let qualityHeight: Int

    var id: String { OfflineStore.key(releaseID: releaseID, typeID: typeID, sourceID: sourceID, position: position) }
}

/// Сохранённая карточка релиза: постер и вся инфа, которую можно показать без интернета.
struct OfflineRelease: Codable, Identifiable, Hashable {
    let releaseID: Int
    let title: String
    let originalTitle: String?
    let image: String?
    let year: String?
    let genres: String?
    let grade: Double?
    let episodesTotal: Int?
    let description: String?
    let statusName: String?
    let categoryName: String?
    let country: String?
    let studio: String?
    let director: String?
    let author: String?
    let duration: Int?
    let releaseDate: String?
    let ageText: String?
    var posterFile: String?

    var id: Int { releaseID }
}

private struct OfflineIndex: Codable {
    var items: [OfflineItem] = []
    var releases: [OfflineRelease] = []
}

/// Задание фоновой загрузки: всё, что нужно, чтобы докачать файл после перезапуска приложения.
private struct DownloadMeta: Codable {
    let key: String
    let urlString: String
    let headers: [String: String]
    let releaseID: Int
    let typeID: Int
    let typeName: String
    let typeIsSubtitles: Bool
    let sourceID: Int
    let sourceName: String
    let position: Int
    let title: String?
    let fileName: String
    let qualityHeight: Int
}

/// Скачивает серии в память приложения и играет их без интернета.
/// Загрузка идёт фоновой сессией iOS: файл качается, даже когда приложение свёрнуто.
final class OfflineStore: NSObject, ObservableObject {
    static let shared = OfflineStore()

    @Published private(set) var items: [String: OfflineItem] = [:]
    @Published private(set) var releases: [Int: OfflineRelease] = [:]
    @Published private(set) var progress: [String: Double] = [:]
    @Published private(set) var failed: Set<String> = []

    private let folder: URL
    private let postersFolder: URL
    private var pending: [String: DownloadMeta] = [:]
    private var pendingOrder: [String] = []
    private var activeKeys = Set<String>()
    private var resolving = 0
    private let maxConcurrent = 2
    private var pendingResolveJobs: [() -> Void] = []

    static let minimumFileSize: Int64 = 50_000

    static func key(releaseID: Int, typeID: Int, sourceID: Int, position: Int) -> String {
        "\(releaseID)-\(typeID)-\(sourceID)-\(position)"
    }

    private var indexURL: URL { folder.appendingPathComponent("index.json") }
    private var pendingURL: URL { folder.appendingPathComponent("pending.json") }

    private override init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        folder = docs.appendingPathComponent("Offline", isDirectory: true)
        postersFolder = folder.appendingPathComponent("posters", isDirectory: true)
        super.init()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: postersFolder, withIntermediateDirectories: true)
        loadIndex()
        loadPending()
        let downloads = BackgroundDownloads.shared
        downloads.onProgress = { [weak self] key, value in self?.progress[key] = value }
        downloads.onFile = { [weak self] key, location in self?.finishFile(key: key, location: location) }
        downloads.onComplete = { [weak self] key, error in self?.complete(key: key, error: error) }
        // Подхватываем задачи, которые iOS уже качает или докачивает в фоне.
        downloads.restore { [weak self] keys in
            guard let self else { return }
            self.activeKeys = keys
            self.pump()
        }
    }

    // MARK: - Состояние

    func localURL(releaseID: Int, typeID: Int, sourceID: Int, position: Int) -> URL? {
        let k = Self.key(releaseID: releaseID, typeID: typeID, sourceID: sourceID, position: position)
        guard let item = items[k] else { return nil }
        let url = folder.appendingPathComponent(item.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func fileURL(for item: OfflineItem) -> URL {
        folder.appendingPathComponent(item.fileName)
    }

    func isDownloaded(releaseID: Int, typeID: Int, sourceID: Int, position: Int) -> Bool {
        localURL(releaseID: releaseID, typeID: typeID, sourceID: sourceID, position: position) != nil
    }

    func isDownloading(releaseID: Int, typeID: Int, sourceID: Int, position: Int) -> Bool {
        let k = Self.key(releaseID: releaseID, typeID: typeID, sourceID: sourceID, position: position)
        return progress[k] != nil || pending[k] != nil || activeKeys.contains(k)
    }

    func downloadProgress(releaseID: Int, typeID: Int, sourceID: Int, position: Int) -> Double? {
        let k = Self.key(releaseID: releaseID, typeID: typeID, sourceID: sourceID, position: position)
        return progress[k] ?? (pending[k] != nil ? 0 : nil)
    }

    func didFail(releaseID: Int, typeID: Int, sourceID: Int, position: Int) -> Bool {
        failed.contains(Self.key(releaseID: releaseID, typeID: typeID, sourceID: sourceID, position: position))
    }

    // MARK: - Скачанные списки для офлайна

    func cachedTypes(releaseID: Int) -> [ReleaseType] {
        var seen = Set<Int>()
        var result: [ReleaseType] = []
        for item in items.values where item.releaseID == releaseID {
            guard !seen.contains(item.typeID) else { continue }
            seen.insert(item.typeID)
            result.append(ReleaseType(
                id: item.typeID, name: item.typeName, icon: nil,
                isSub: item.typeIsSubtitles, episodesCount: nil, viewCount: nil,
                workers: nil, pinned: nil, quality: nil
            ))
        }
        return result.sorted { $0.name < $1.name }
    }

    func cachedSource(releaseID: Int, typeID: Int) -> ReleaseSource? {
        guard let item = items.values.first(where: { $0.releaseID == releaseID && $0.typeID == typeID }) else { return nil }
        return ReleaseSource(id: item.sourceID, name: item.sourceName, episodesCount: nil, quality: nil, isViewed: nil, pinned: nil)
    }

    func cachedEpisodes(releaseID: Int, typeID: Int, sourceID: Int?) -> [ReleaseEpisode] {
        let list = items.values.filter {
            $0.releaseID == releaseID && $0.typeID == typeID && (sourceID == nil || $0.sourceID == sourceID)
        }
        return list.sorted { $0.position < $1.position }.map {
            ReleaseEpisode(position: $0.position, name: $0.title, url: nil, iframe: nil, quality: nil, isWatched: nil, playbackPosition: nil)
        }
    }

    /// Все скачанные серии релиза по порядку.
    func downloadedEpisodes(releaseID: Int) -> [OfflineItem] {
        items.values.filter { $0.releaseID == releaseID }.sorted {
            if $0.typeName != $1.typeName { return $0.typeName < $1.typeName }
            return $0.position < $1.position
        }
    }

    func downloadedCount(releaseID: Int) -> Int {
        items.values.filter { $0.releaseID == releaseID }.count
    }

    /// Скачанные релизы для офлайн-режима на главной.
    var downloadedReleases: [OfflineRelease] {
        releases.values.filter { downloadedCount(releaseID: $0.releaseID) > 0 }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    // MARK: - Скачивание

    @MainActor
    func download(release: Release, type: ReleaseType, source: ReleaseSource, episode: ReleaseEpisode, height: Int? = nil) {
        let k = Self.key(releaseID: release.id, typeID: type.id, sourceID: source.id, position: episode.position)
        guard items[k] == nil, progress[k] == nil, pending[k] == nil else { return }
        failed.remove(k)
        progress[k] = 0
        saveRelease(release)
        schedule { [weak self] in
            guard let self else { return }
            Task { @MainActor in
                await self.resolveAndStart(release: release, type: type, source: source, episode: episode, height: height, key: k)
                self.resolveFinished()
            }
        }
    }

    /// Готовим ссылку на видео (не больше двух одновременно), затем отдаём файл фоновой загрузке iOS.
    private func schedule(_ job: @escaping () -> Void) {
        if resolving < maxConcurrent {
            resolving += 1
            job()
        } else {
            pendingResolveJobs.append(job)
        }
    }

    private func resolveFinished() {
        resolving = max(0, resolving - 1)
        if !pendingResolveJobs.isEmpty {
            let next = pendingResolveJobs.removeFirst()
            resolving += 1
            next()
        }
    }

    @MainActor
    private func resolveAndStart(release: Release, type: ReleaseType, source: ReleaseSource, episode: ReleaseEpisode, height: Int?, key k: String) async {
        let api = AnixartAPI()
        do {
            let stream: PreparedStream
            // Kodik выключен: скачиваем только с Animelib.
            if StreamExtractor.kodikEnabled, source.id != AnimelibAPI.sourceID {
                let target = try await api.target(releaseID: release.id, sourceID: source.id, position: episode.position)
                guard let raw = target.playableURLString, let url = URL(string: raw) else {
                    throw StreamError.empty
                }
                stream = try await StreamExtractor.prepare(pageURL: url, position: episode.position)
            } else {
                guard source.id == AnimelibAPI.sourceID, let raw = episode.url,
                      let epID = Int(raw.components(separatedBy: "/").last ?? "") else {
                    throw StreamError.empty
                }
                stream = try await AnimelibAPI.stream(episodeID: epID, preferredTeam: type.name)
            }
            guard let pick = Self.pick(stream.qualities, preferredHeight: height) else { throw StreamError.empty }
            // Скачать можно только прямой файл. HLS-плейлист (m3u8) не видео.
            let link = pick.url.absoluteString.lowercased()
            if link.contains(".m3u8") { throw StreamError.empty }
            let fileName = "r\(release.id)_t\(type.id)_s\(source.id)_p\(episode.position).mp4"
            let meta = DownloadMeta(
                key: k, urlString: pick.url.absoluteString, headers: stream.headers,
                releaseID: release.id, typeID: type.id, typeName: type.name,
                typeIsSubtitles: type.isSubtitles, sourceID: source.id, sourceName: source.name,
                position: episode.position, title: episode.title, fileName: fileName,
                qualityHeight: pick.height
            )
            enqueue(meta)
        } catch {
            progress[k] = nil
            failed.insert(k)
        }
    }

    private func enqueue(_ meta: DownloadMeta) {
        pending[meta.key] = meta
        if !pendingOrder.contains(meta.key) { pendingOrder.append(meta.key) }
        progress[meta.key] = 0
        savePending()
        pump()
    }

    /// Держим в фоне не больше двух загрузок, остальные ждут очереди.
    private func pump() {
        while activeKeys.count < maxConcurrent {
            guard let nextKey = pendingOrder.first(where: { pending[$0] != nil && !activeKeys.contains($0) }) else { break }
            guard let meta = pending[nextKey], let url = URL(string: meta.urlString) else {
                pendingOrder.removeAll { $0 == nextKey }
                continue
            }
            activeKeys.insert(nextKey)
            BackgroundDownloads.shared.start(key: nextKey, url: url, headers: meta.headers)
        }
    }

    private func finishFile(key: String, location: URL) {
        guard let meta = pending[key] else { return }
        let size = (try? FileManager.default.attributesOfItem(atPath: location.path)[.size] as? NSNumber)?.int64Value ?? 0
        guard size >= Self.minimumFileSize else {
            pending[key] = nil
            pendingOrder.removeAll { $0 == key }
            progress[key] = nil
            failed.insert(key)
            savePending()
            return
        }
        let final = folder.appendingPathComponent(meta.fileName)
        do {
            try? FileManager.default.removeItem(at: final)
            try FileManager.default.moveItem(at: location, to: final)
        } catch {
            pending[key] = nil
            progress[key] = nil
            failed.insert(key)
            savePending()
            return
        }
        items[key] = OfflineItem(
            releaseID: meta.releaseID, typeID: meta.typeID, typeName: meta.typeName,
            typeIsSubtitles: meta.typeIsSubtitles, sourceID: meta.sourceID, sourceName: meta.sourceName,
            position: meta.position, title: meta.title, fileName: meta.fileName,
            qualityHeight: meta.qualityHeight
        )
        pending[key] = nil
        pendingOrder.removeAll { $0 == key }
        progress[key] = nil
        saveIndex()
        savePending()
    }

    private func complete(key: String, error: Error?) {
        activeKeys.remove(key)
        if error != nil {
            if pending[key] != nil || progress[key] != nil {
                pending[key] = nil
                pendingOrder.removeAll { $0 == key }
                progress[key] = nil
                failed.insert(key)
                savePending()
            }
        } else if pending[key] != nil {
            // Файл не сохранился (например, сервер вернул ошибку).
            pending[key] = nil
            pendingOrder.removeAll { $0 == key }
            progress[key] = nil
            failed.insert(key)
            savePending()
        }
        pump()
    }

    @MainActor
    func delete(releaseID: Int, typeID: Int, sourceID: Int, position: Int) {
        let k = Self.key(releaseID: releaseID, typeID: typeID, sourceID: sourceID, position: position)
        guard let item = items[k] else { return }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(item.fileName))
        items[k] = nil
        failed.remove(k)
        if downloadedCount(releaseID: releaseID) == 0 { releases[releaseID] = nil }
        saveIndex()
    }

    private func saveRelease(_ release: Release) {
        let existingPoster = releases[release.id]?.posterFile
        releases[release.id] = OfflineRelease(
            releaseID: release.id, title: release.title, originalTitle: release.originalTitle,
            image: release.image, year: release.year, genres: release.genres, grade: release.grade,
            episodesTotal: release.episodesTotal, description: release.description,
            statusName: release.status?.name, categoryName: release.category?.name,
            country: release.country, studio: release.studio, director: release.director,
            author: release.author, duration: release.duration, releaseDate: release.releaseDate,
            ageText: release.ageText, posterFile: existingPoster
        )
        savePoster(releaseID: release.id, image: release.image)
    }

    /// Скачивает постер рядом с сериями, чтобы карточка была с картинкой без интернета.
    private func savePoster(releaseID: Int, image: String?) {
        let name = "poster_\(releaseID).jpg"
        let target = postersFolder.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: target.path), releases[releaseID]?.posterFile == name { return }
        guard let url = PosterURL.make(image, width: 400) else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            var request = URLRequest(url: url)
            request.timeoutInterval = 20
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  data.count > 500 else { return }
            guard let fresh = self.releases[releaseID] else { return }
            try? data.write(to: target, options: .atomic)
            var updated = fresh
            updated.posterFile = name
            self.releases[releaseID] = updated
            self.saveIndex()
        }
    }

    /// Локальный постер, если скачан, иначе обычный адрес.
    func posterURL(for release: OfflineRelease, width: Int? = nil) -> URL? {
        if let file = release.posterFile {
            let url = postersFolder.appendingPathComponent(file)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return PosterURL.make(release.image, width: width)
    }

    /// Собирает Release из сохранённой карточки, чтобы открыть плеер офлайн.
    func makeRelease(_ r: OfflineRelease) -> Release {
        Release(
            id: r.releaseID, titleRu: r.title, titleOriginal: r.originalTitle, titleAlt: nil,
            image: r.image, year: r.year, genres: r.genres, grade: r.grade, rating: nil,
            episodesTotal: r.episodesTotal, episodesReleased: nil, description: r.description,
            status: NamedRef(id: nil, name: r.statusName), category: NamedRef(id: nil, name: r.categoryName),
            source: nil, country: r.country, studio: r.studio, director: r.director, author: r.author,
            duration: r.duration, releaseDate: r.releaseDate, ageRating: nil, isFavorite: nil,
            isViewed: nil, profileListStatus: nil, lastViewEpisode: nil, lastViewTimestamp: nil,
            isAdult: nil, favoritesCount: nil, commentCount: nil
        )
    }

    /// По умолчанию 1080p, если его нет — ближайшее ниже, потом лучшее из доступного.
    private static func pick(_ qualities: [PlayableQuality], preferredHeight: Int? = nil) -> PlayableQuality? {
        let direct = qualities.filter { !$0.url.absoluteString.lowercased().contains(".m3u8") }
        let pool = direct.isEmpty ? qualities : direct
        guard !pool.isEmpty else { return nil }
        let want = preferredHeight ?? 1080
        if let exact = pool.first(where: { $0.height == want }) { return exact }
        if let under = pool.filter({ $0.height > 0 && $0.height < want }).max(by: { $0.height < $1.height }) { return under }
        if let best = pool.max(by: { $0.height < $1.height }) { return best }
        return pool.first
    }

    // MARK: - Индекс и очередь

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL) else { return }
        let decoder = JSONDecoder()
        var loadedItems: [OfflineItem] = []
        var loadedReleases: [OfflineRelease] = []
        if let index = try? decoder.decode(OfflineIndex.self, from: data) {
            loadedItems = index.items
            loadedReleases = index.releases
        } else if let list = try? decoder.decode([OfflineItem].self, from: data) {
            loadedItems = list
        }
        var map: [String: OfflineItem] = [:]
        for item in loadedItems {
            let url = folder.appendingPathComponent(item.fileName)
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
            if size >= Self.minimumFileSize {
                map[item.id] = item
            } else {
                // Битый или недокачанный файл убираем, чтобы не показывать его скачанным.
                try? FileManager.default.removeItem(at: url)
            }
        }
        items = map
        var relMap: [Int: OfflineRelease] = [:]
        for var r in loadedReleases where map.values.contains(where: { $0.releaseID == r.releaseID }) {
            if let file = r.posterFile, !FileManager.default.fileExists(atPath: postersFolder.appendingPathComponent(file).path) {
                r.posterFile = nil
            }
            relMap[r.releaseID] = r
        }
        releases = relMap
    }

    private func saveIndex() {
        let index = OfflineIndex(items: Array(items.values), releases: Array(releases.values))
        if let data = try? JSONEncoder().encode(index) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }

    private func loadPending() {
        guard let data = try? Data(contentsOf: pendingURL),
              let list = try? JSONDecoder().decode([DownloadMeta].self, from: data) else { return }
        for meta in list where items[meta.key] == nil {
            pending[meta.key] = meta
            pendingOrder.append(meta.key)
            progress[meta.key] = 0
        }
    }

    private func savePending() {
        let list = pendingOrder.compactMap { pending[$0] }
        if let data = try? JSONEncoder().encode(list) {
            try? data.write(to: pendingURL, options: .atomic)
        }
    }
}

/// Фоновая сессия iOS для скачивания серий: продолжает качать, когда приложение свёрнуто.
final class BackgroundDownloads: NSObject, URLSessionDownloadDelegate {
    static let shared = BackgroundDownloads()

    var onProgress: ((String, Double) -> Void)?
    var onFile: ((String, URL) -> Void)?
    var onComplete: ((String, Error?) -> Void)?

    private var session: URLSession!
    private var completionHandler: (() -> Void)?

    private override init() {
        super.init()
        let id = (Bundle.main.bundleIdentifier ?? "io.github.x1whey.aninami") + ".downloads"
        let config = URLSessionConfiguration.background(withIdentifier: id)
        config.isDiscretionary = false
        config.sessionSendsLaunchEvents = true
        config.httpMaximumConnectionsPerHost = 4
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 3600
        session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }

    func restore(_ handler: @escaping (Set<String>) -> Void) {
        session.getAllTasks { tasks in
            DispatchQueue.main.async {
                var keys = Set<String>()
                for t in tasks {
                    if let d = t.taskDescription, !d.isEmpty { keys.insert(d) }
                }
                handler(keys)
            }
        }
    }

    func start(key: String, url: URL, headers: [String: String]) {
        var req = URLRequest(url: url)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        let task = session.downloadTask(with: req)
        task.taskDescription = key
        task.resume()
    }

    func handleEvents(_ completion: @escaping () -> Void) {
        completionHandler = completion
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async {
            self.completionHandler?()
            self.completionHandler = nil
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let key = downloadTask.taskDescription, totalBytesExpectedToWrite > 0 else { return }
        onProgress?(key, min(1, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let key = downloadTask.taskDescription else { return }
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return }
        onFile?(key, location)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let key = task.taskDescription else { return }
        onComplete?(key, error)
    }
}
