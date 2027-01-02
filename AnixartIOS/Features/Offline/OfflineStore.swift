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
    let title: String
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

/// Скачивает серии в память приложения и играет их без интернета.
/// Файлы лежат в Documents/Offline, список скачанного — в index.json рядом.
final class OfflineStore: NSObject, ObservableObject {
    static let shared = OfflineStore()

    @Published private(set) var items: [String: OfflineItem] = [:]
    @Published private(set) var releases: [Int: OfflineRelease] = [:]
    @Published private(set) var progress: [String: Double] = [:]
    @Published private(set) var failed: Set<String> = []

    private let folder: URL
    private let postersFolder: URL
    private var active: [String: FileDownloader] = [:]

    /// Очередь загрузок: не больше двух файлов одновременно.
    private var running = 0
    private let maxConcurrent = 2
    private var pendingJobs: [() -> Void] = []

    /// Минимальный размер настоящего видео: всё, что меньше, — битый файл или плейлист.
    static let minimumFileSize: Int64 = 50_000

    static func key(releaseID: Int, typeID: Int, sourceID: Int, position: Int) -> String {
        "\(releaseID)-\(typeID)-\(sourceID)-\(position)"
    }

    private var indexURL: URL { folder.appendingPathComponent("index.json") }

    private override init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        folder = docs.appendingPathComponent("Offline", isDirectory: true)
        postersFolder = folder.appendingPathComponent("posters", isDirectory: true)
        super.init()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: postersFolder, withIntermediateDirectories: true)
        loadIndex()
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
        progress[Self.key(releaseID: releaseID, typeID: typeID, sourceID: sourceID, position: position)] != nil
    }

    func downloadProgress(releaseID: Int, typeID: Int, sourceID: Int, position: Int) -> Double? {
        progress[Self.key(releaseID: releaseID, typeID: typeID, sourceID: sourceID, position: position)]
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
        guard items[k] == nil, progress[k] == nil else { return }
        failed.remove(k)
        progress[k] = 0
        saveRelease(release)
        schedule { [weak self] in
            guard let self else { return }
            Task { @MainActor in
                await self.runDownload(release: release, type: type, source: source, episode: episode, height: height, key: k)
                self.jobFinished()
            }
        }
    }

    private func schedule(_ job: @escaping () -> Void) {
        if running < maxConcurrent {
            running += 1
            job()
        } else {
            pendingJobs.append(job)
        }
    }

    private func jobFinished() {
        running = max(0, running - 1)
        if !pendingJobs.isEmpty {
            let next = pendingJobs.removeFirst()
            running += 1
            next()
        }
    }

    @MainActor
    private func runDownload(release: Release, type: ReleaseType, source: ReleaseSource, episode: ReleaseEpisode, height: Int?, key k: String) async {
        let api = AnixartAPI()
        let folder = self.folder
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
            let temp = folder.appendingPathComponent(fileName + ".part")
            try? FileManager.default.removeItem(at: temp)
            let downloader = FileDownloader(
                url: pick.url, headers: stream.headers, destination: temp,
                onProgress: { [weak self] value in
                    Task { @MainActor in self?.progress[k] = value }
                }
            )
            active[k] = downloader
            let saved = try await downloader.start()
            let size = (try? FileManager.default.attributesOfItem(atPath: saved.path)[.size] as? NSNumber)?.int64Value ?? 0
            guard size >= Self.minimumFileSize else {
                try? FileManager.default.removeItem(at: saved)
                throw StreamError.empty
            }
            let final = folder.appendingPathComponent(fileName)
            try? FileManager.default.removeItem(at: final)
            try FileManager.default.moveItem(at: saved, to: final)
            active[k] = nil
            progress[k] = nil
            items[k] = OfflineItem(
                releaseID: release.id, typeID: type.id, typeName: type.name,
                typeIsSubtitles: type.isSubtitles, sourceID: source.id, sourceName: source.name,
                position: episode.position, title: episode.title, fileName: fileName,
                qualityHeight: pick.height
            )
            saveIndex()
        } catch {
            active[k] = nil
            progress[k] = nil
            failed.insert(k)
        }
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

    // MARK: - Индекс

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
}

/// Системная загрузка файла: iOS сама пишет поток на диск, прогресс шлётся не чаще 5 раз в секунду.
private final class FileDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let url: URL
    private let headers: [String: String]
    private let destination: URL
    private let onProgress: @Sendable (Double) -> Void
    private var continuation: CheckedContinuation<URL, Error>?
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var lastSent = Date.distantPast
    private var moved = false
    private var failure: Error?
    private var finished = false

    init(url: URL, headers: [String: String], destination: URL, onProgress: @escaping @Sendable (Double) -> Void) {
        self.url = url
        self.headers = headers
        self.destination = destination
        self.onProgress = onProgress
    }

    func start() async throws -> URL {
        try await withCheckedThrowingContinuation { cont in
            self.continuation = cont
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 3600
            config.httpMaximumConnectionsPerHost = 4
            let s = URLSession(configuration: config, delegate: self, delegateQueue: nil)
            session = s
            var request = URLRequest(url: url)
            for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
            let t = s.downloadTask(with: request)
            task = t
            t.resume()
        }
    }

    private func finish(_ result: Result<URL, Error>) {
        guard !finished else { return }
        finished = true
        session?.finishTasksAndInvalidate()
        session = nil
        continuation?.resume(with: result)
        continuation = nil
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let now = Date()
        guard now.timeIntervalSince(lastSent) >= 0.2 else { return }
        lastSent = now
        onProgress(min(1, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            failure = APIError.httpStatus(http.statusCode)
            return
        }
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
            moved = true
        } catch {
            failure = error
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            finish(.failure(error))
        } else if let failure {
            finish(.failure(failure))
        } else if moved {
            onProgress(1)
            finish(.success(destination))
        } else {
            finish(.failure(StreamError.empty))
        }
    }
}
