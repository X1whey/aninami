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

/// Скачивает серии в память приложения и играет их без интернета.
/// Файлы лежат в Documents/Offline, список скачанного — в index.json рядом.
final class OfflineStore: NSObject, ObservableObject {
    static let shared = OfflineStore()

    @Published private(set) var items: [String: OfflineItem] = [:]
    @Published private(set) var progress: [String: Double] = [:]
    @Published private(set) var failed: Set<String> = []

    private let folder: URL
    private var active: [String: FileDownloader] = [:]

    static func key(releaseID: Int, typeID: Int, sourceID: Int, position: Int) -> String {
        "\(releaseID)-\(typeID)-\(sourceID)-\(position)"
    }

    private var indexURL: URL { folder.appendingPathComponent("index.json") }

    private override init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        folder = docs.appendingPathComponent("Offline", isDirectory: true)
        super.init()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        loadIndex()
    }

    // MARK: - Состояние

    func localURL(releaseID: Int, typeID: Int, sourceID: Int, position: Int) -> URL? {
        let k = Self.key(releaseID: releaseID, typeID: typeID, sourceID: sourceID, position: position)
        guard let item = items[k] else { return nil }
        let url = folder.appendingPathComponent(item.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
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

    /// Озвучки релиза, у которых есть скачанные серии — чтобы экран «Выберите вариант» открывался без сети.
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

    /// Источник, из которого есть скачанные серии у озвучки (чтобы открыть список без сети).
    func cachedSource(releaseID: Int, typeID: Int) -> ReleaseSource? {
        guard let item = items.values.first(where: { $0.releaseID == releaseID && $0.typeID == typeID }) else { return nil }
        return ReleaseSource(id: item.sourceID, name: item.sourceName, episodesCount: nil, quality: nil, isViewed: nil, pinned: nil)
    }

    /// Скачанные серии конкретной озвучки одного источника (для экрана серий без сети).
    func cachedEpisodes(releaseID: Int, typeID: Int, sourceID: Int?) -> [ReleaseEpisode] {
        let list = items.values.filter {
            $0.releaseID == releaseID && $0.typeID == typeID && (sourceID == nil || $0.sourceID == sourceID)
        }
        return list.sorted { $0.position < $1.position }.map {
            ReleaseEpisode(position: $0.position, name: $0.title, url: nil, iframe: nil, quality: nil, isWatched: nil, playbackPosition: nil)
        }
    }

    // MARK: - Скачивание

    @MainActor
    func download(release: Release, type: ReleaseType, source: ReleaseSource, episode: ReleaseEpisode) {
        let k = Self.key(releaseID: release.id, typeID: type.id, sourceID: source.id, position: episode.position)
        guard items[k] == nil, progress[k] == nil else { return }
        failed.remove(k)
        progress[k] = 0
        let api = AnixartAPI()
        let folder = self.folder
        Task { @MainActor in
            do {
                let stream: PreparedStream
                if source.id == AnimelibAPI.sourceID {
                    guard let raw = episode.url, let epID = Int(raw.components(separatedBy: "/").last ?? "") else {
                        throw StreamError.empty
                    }
                    stream = try await AnimelibAPI.stream(episodeID: epID, preferredTeam: type.name)
                } else {
                    let target = try await api.target(releaseID: release.id, sourceID: source.id, position: episode.position)
                    guard let raw = target.playableURLString, let url = URL(string: raw) else {
                        throw StreamError.empty
                    }
                    stream = try await StreamExtractor.prepare(pageURL: url, position: episode.position)
                }
                guard let pick = Self.pick(stream.qualities) else { throw StreamError.empty }
                let fileName = "r\(release.id)_t\(type.id)_s\(source.id)_p\(episode.position).mp4"
                let temp = folder.appendingPathComponent(fileName + ".part")
                try? FileManager.default.removeItem(at: temp)
                let downloader = FileDownloader(
                    url: pick.url, headers: stream.headers, temp: temp,
                    onProgress: { [weak self] value in
                        Task { @MainActor in self?.progress[k] = value }
                    }
                )
                active[k] = downloader
                _ = try await downloader.start()
                let final = folder.appendingPathComponent(fileName)
                try? FileManager.default.removeItem(at: final)
                try FileManager.default.moveItem(at: temp, to: final)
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
    }

    @MainActor
    func delete(releaseID: Int, typeID: Int, sourceID: Int, position: Int) {
        let k = Self.key(releaseID: releaseID, typeID: typeID, sourceID: sourceID, position: position)
        guard let item = items[k] else { return }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(item.fileName))
        items[k] = nil
        failed.remove(k)
        saveIndex()
    }

    private static func pick(_ qualities: [PlayableQuality]) -> PlayableQuality? {
        guard !qualities.isEmpty else { return nil }
        if let hd = qualities.first(where: { $0.height == 1080 }) { return hd }
        if let under = qualities.filter({ $0.height > 0 && $0.height <= 1080 }).max(by: { $0.height < $1.height }) { return under }
        if let best = qualities.max(by: { $0.height < $1.height }) { return best }
        return qualities.first
    }

    // MARK: - Индекс

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let list = try? JSONDecoder().decode([OfflineItem].self, from: data) else { return }
        var map: [String: OfflineItem] = [:]
        for item in list {
            let url = folder.appendingPathComponent(item.fileName)
            if FileManager.default.fileExists(atPath: url.path) { map[item.id] = item }
        }
        items = map
    }

    private func saveIndex() {
        let list = Array(items.values)
        if let data = try? JSONEncoder().encode(list) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }
}

/// Скачивание одного файла с прогрессом и заголовками источника.
private final class FileDownloader: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let url: URL
    private let headers: [String: String]
    private let temp: URL
    private let onProgress: @Sendable (Double) -> Void
    private var continuation: CheckedContinuation<URL, Error>?
    private var session: URLSession?
    private var handle: FileHandle?
    private var expected: Int64 = -1
    private var received: Int64 = 0
    private var finished = false

    init(url: URL, headers: [String: String], temp: URL, onProgress: @escaping @Sendable (Double) -> Void) {
        self.url = url
        self.headers = headers
        self.temp = temp
        self.onProgress = onProgress
    }

    func start() async throws -> URL {
        try await withCheckedThrowingContinuation { cont in
            self.continuation = cont
            FileManager.default.createFile(atPath: temp.path, contents: nil)
            handle = try? FileHandle(forWritingTo: temp)
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 3600
            let s = URLSession(configuration: config, delegate: self, delegateQueue: nil)
            session = s
            var request = URLRequest(url: url)
            for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
            s.dataTask(with: request).resume()
        }
    }

    private func finish(_ result: Result<URL, Error>) {
        guard !finished else { return }
        finished = true
        try? handle?.close()
        handle = nil
        session?.invalidateAndCancel()
        session = nil
        continuation?.resume(with: result)
        continuation = nil
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            completionHandler(.cancel)
            finish(.failure(APIError.httpStatus(http.statusCode)))
            return
        }
        expected = response.expectedContentLength
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        handle?.write(data)
        received += Int64(data.count)
        if expected > 0 {
            onProgress(min(1, Double(received) / Double(expected)))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            finish(.failure(error))
        } else {
            finish(.success(temp))
        }
    }
}
