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
    let favoritesCount: Int?
    let commentCount: Int?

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
        PosterURL.make(image)
    }

    /// Постер уменьшенной ширины через прокси (для маленьких плиток и каруселей).
    func posterURL(width: Int) -> URL? {
        PosterURL.make(image, width: width)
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
    let icon: String?
    let isSub: Bool?
    let episodesCount: Int?
    let viewCount: Int?
    let workers: String?
    let pinned: Bool?
    let quality: Int?

    var iconURL: URL? {
        PosterURL.make(icon, width: 120)
    }

    var isSubtitles: Bool { isSub ?? false }

    var episodesText: String {
        guard let count = episodesCount, count > 0 else { return "Нет серий" }
        return "\(count) \(Self.episodesWord(count))"
    }

    var viewsText: String? {
        guard let viewCount, viewCount > 0 else { return nil }
        if viewCount >= 1000 {
            let value = Double(viewCount) / 1000
            return value >= 100 ? "\(Int(value))K" : String(format: "%.1fK", value)
        }
        return "\(viewCount)"
    }

    private static func episodesWord(_ count: Int) -> String {
        let mod100 = count % 100
        let mod10 = count % 10
        if mod100 >= 11 && mod100 <= 14 { return "эпизодов" }
        if mod10 == 1 { return "эпизод" }
        if mod10 >= 2 && mod10 <= 4 { return "эпизода" }
        return "эпизодов"
    }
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

    /// Ссылка для плеера: у Kodik та же рабочая логика, что и в вебе, — без query-подписи.
    var playableURLString: String? {
        guard let url, !url.isEmpty else { return nil }
        if url.lowercased().contains("kodik") {
            return url.components(separatedBy: "?").first
        }
        return url
    }
}

/// Картинки Anixart: старые постеры приходят хэшем без адреса, новые — полным URL
/// (s.anixmirai.com, s3.anixmirai.com, imgur и др.).
/// Свои домены идут через прокси weserv, потому что s.anixmirai.com из Украины
/// напрямую не открывается. Прокси понимает только полный URL со схемой.
/// Остальные адреса (imgur и т.п.) weserv не берёт (404) — грузим их напрямую.
enum PosterURL {
    /// width — попросить у прокси уменьшенную картинку, чтобы не тянуть 1000 px в плитку 132 pt.
    static func make(_ raw: String?, width: Int? = nil) -> URL? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let full: String
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
            full = raw
        } else {
            full = "https://s.anixmirai.com/posters/\(raw).jpg"
        }
        guard let host = URL(string: full)?.host?.lowercased() else { return nil }
        if host.hasSuffix("anixmirai.com") {
            let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
            let encoded = full.addingPercentEncoding(withAllowedCharacters: allowed) ?? full
            var link = "https://images.weserv.nl/?url=" + encoded
            if let width { link += "&w=\(width)" }
            return URL(string: link)
        }
        return URL(string: full)
    }
}

struct Profile: Decodable, Identifiable, Hashable {
    let id: Int?
    let login: String?
    let name: String?
    let nickname: String?
    let avatar: String?
    let avatarOriginal: String?
    let privilegesLevel: Int?
    let ratingScore: Int?
    let isSponsor: Bool?
    let isBanned: Bool?

    var avatarURL: URL? {
        for value in [avatarOriginal, avatar] {
            if let value, !value.isEmpty { return URL(string: value) }
        }
        return nil
    }

    var displayName: String {
        for value in [name, login, nickname] {
            if let value, !value.isEmpty { return value }
        }
        return "Аккаунт Aninami"
    }
}

extension Notification.Name {
    static let anixartSessionExpired = Notification.Name("AnixartSessionExpired")
}
