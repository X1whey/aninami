import Foundation
import Combine

struct HistoryEntry: Codable, Identifiable, Hashable {
    let releaseID: Int
    var title: String
    var poster: String?
    var typeID: Int
    var typeName: String
    var sourceID: Int
    var sourceName: String
    var position: Int
    var progress: Double
    var duration: Double
    var updatedAt: Date

    var id: String { "\(releaseID)-\(typeID)-\(sourceID)-\(position)" }

    var posterURL: URL? {
        PosterURL.make(poster)
    }
}

/// Локальная история просмотра и позиции (без ссылок на потоки).
@MainActor
final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()

    @Published private(set) var entries: [HistoryEntry] = []
    private let key = "anixart.history.v1"

    private init() {
        load()
    }

    func record(releaseID: Int, title: String, poster: String?, typeID: Int, typeName: String,
                sourceID: Int, sourceName: String, position: Int, progress: Double, duration: Double) {
        let entry = HistoryEntry(
            releaseID: releaseID, title: title, poster: poster,
            typeID: typeID, typeName: typeName, sourceID: sourceID, sourceName: sourceName,
            position: position, progress: progress, duration: duration, updatedAt: Date()
        )
        entries.removeAll { $0.id == entry.id }
        entries.insert(entry, at: 0)
        if entries.count > 300 { entries = Array(entries.prefix(300)) }
        save()
    }

    func progress(releaseID: Int, typeID: Int, sourceID: Int, position: Int) -> Double? {
        let id = "\(releaseID)-\(typeID)-\(sourceID)-\(position)"
        return entries.first { $0.id == id }?.progress
    }

    func latest(for releaseID: Int) -> HistoryEntry? {
        entries.first { $0.releaseID == releaseID }
    }

    func entries(for releaseID: Int) -> [HistoryEntry] {
        entries.filter { $0.releaseID == releaseID }
    }

    func remove(at offsets: IndexSet) {
        entries.remove(atOffsets: offsets)
        save()
    }

    func removeAll() {
        entries.removeAll()
        save()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key) else { return }
        if let decoded = try? JSONDecoder().decode([HistoryEntry].self, from: data) {
            entries = decoded
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
