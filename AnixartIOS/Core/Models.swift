import Foundation

struct NamedRef: Decodable, Hashable {
    let id: Int?
    let name: String?
}

struct Release: Decodable, Identifiable, Hashable {
    let id: Int
    let titleRu: String?
    let titleOriginal: String?
    let titleAlt: String?
    let image: String?
    let year: String?
    let genres: String?
    let grade: Double?
    let rating: Int?
    let episodesTotal: Int?
    let episodesReleased: Int?
    let description: String?
    let status: NamedRef?
    let category: NamedRef?
    let source: String?
    let country: String?
    let studio: String?
    let director: String?
    let author: String?
    let duration: Int?
    let releaseDate: String?
    let ageRating: Int?
    let isFavorite: Bool?
    let isViewed: Bool?
    let profileListStatus: Int?
    let lastViewEpisode: Int?
    let lastViewTimestamp: Int?
    let isAdult: Bool?

    var title: String {
        for value in [titleRu, titleOriginal, titleAlt] {
            if let value, !value.isEmpty { return value }
        }
        return "Без названия"
    }

    var originalTitle: String? {
        guard let value = titleOriginal, !value.isEmpty, value != title else { return nil }
        return value
    }

    var posterURL: URL? {
        guard let image, !image.isEmpty else { return nil }
        return URL(string: image)
    }

    var genreList: [String] {
        (genres ?? "")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    var ageText: String? {
        guard let ageRating, ageRating > 0 else { return nil }
        return "\(ageRating)+"
    }

    var ratingText: String? {
        guard let grade, grade > 0 else { return nil }
        return String(format: "%.1f", grade)
    }

    var episodesText: String {
        let total = episodesTotal ?? 0
        if total <= 0 { return category?.name ?? "" }
        return "\(total) эп."
    }
}

struct ReleaseType: Decodable, Identifiable, Hashable {
    let id: Int
    let name: String
    let isSub: Bool?
    let episodesCount: Int?
    let workers: String?
    let pinned: Bool?
    let quality: Int?
}

struct ReleaseSource: Decodable, Identifiable, Hashable {
    let id: Int
    let name: String
    let episodesCount: Int?
    let quality: Int?
    let isViewed: Bool?
    let pinned: Bool?
}

struct ReleaseEpisode: Decodable, Identifiable, Hashable {
    let position: Int
    let name: String?
    let url: String?
    let iframe: Bool?
    let quality: Int?
    let isWatched: Bool?
    let playbackPosition: Int?

    var id: Int { position }

    var title: String {
        if let name, !name.isEmpty { return name }
        return "Серия \(position)"
    }
}

struct EpisodeTarget: Decodable, Hashable {
    let url: String?
    let iframe: Bool?
    let quality: Int?
    let name: String?
    let position: Int?
    let isWatched: Bool?
}

struct Profile: Decodable, Identifiable, Hashable {
    let id: Int?
    let login: String?
    let name: String?
    let avatar: String?
    let privilegesLevel: Int?
    let ratingScore: Int?
    let isSponsor: Bool?
    let isBanned: Bool?

    var avatarURL: URL? {
        guard let avatar, !avatar.isEmpty else { return nil }
        return URL(string: avatar)
    }

    var displayName: String {
        if let name, !name.isEmpty { return name }
        return login ?? "Аккаунт Anixart"
    }
}

extension Notification.Name {
    static let anixartSessionExpired = Notification.Name("AnixartSessionExpired")
}
