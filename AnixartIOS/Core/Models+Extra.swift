import Foundation

// MARK: - Обзор (discover/hub)

struct HubBanner: Decodable, Identifiable, Hashable {
    let id: Int
    let title: String?
    let description: String?
    let image: String?
    let type: Int?
    let action: String?

    var imageURL: URL? { PosterURL.make(image) }

    /// type 1 — баннер открывает релиз, id лежит в action.
    var releaseID: Int? {
        guard let action else { return nil }
        return Int(action)
    }
}

struct DiscoverHub: Decodable {
    let code: Int?
    let interesting: [HubBanner]?
    let recommendations: [Release]?
    let watching: [Release]?
    let discussing: [Release]?
    let collections: [AniCollection]?
    let comments: [HubComment]?
}

// MARK: - Комментарии недели (discover/hub: comments)

struct HubComment: Decodable, Identifiable, Hashable {
    let id: Int
    let profile: Profile?
    let message: String?
    let timestamp: Int?
    let voteCount: Int?
    let replyCount: Int?
    let isSpoiler: Bool?
    let isDeleted: Bool?
    let release: Release?
    /// Мой голос: 1 — лайк, -1 — дизлайк, 0 — нет.
    let vote: Int?
    let canLike: Bool?

    enum CodingKeys: String, CodingKey {
        case id, profile, message, timestamp, voteCount, replyCount, isSpoiler, isDeleted, release, vote, canLike
    }

    /// `release` в ответе бывает то объектом релиза, то числом (id), поэтому разбираем его
    /// терпимо: иначе один такой комментарий ломает весь разбор discover/hub.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        profile = try? container.decode(Profile.self, forKey: .profile)
        message = try? container.decode(String.self, forKey: .message)
        timestamp = try? container.decode(Int.self, forKey: .timestamp)
        voteCount = try? container.decode(Int.self, forKey: .voteCount)
        replyCount = try? container.decode(Int.self, forKey: .replyCount)
        isSpoiler = try? container.decode(Bool.self, forKey: .isSpoiler)
        isDeleted = try? container.decode(Bool.self, forKey: .isDeleted)
        release = try? container.decode(Release.self, forKey: .release)
        vote = try? container.decode(Int.self, forKey: .vote)
        canLike = try? container.decode(Bool.self, forKey: .canLike)
    }

    var date: Date? {
        guard let timestamp, timestamp > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(timestamp))
    }

    var authorName: String {
        profile?.displayName ?? "Аноним"
    }
}

// MARK: - Коллекции

struct AniCollection: Decodable, Identifiable, Hashable {
    let id: Int
    let title: String?
    let description: String?
    let image: String?
    let releases: [Release]?
    let creator: Profile?
    let releaseCount: Int?
    let favoriteCount: Int?

    var coverURL: URL? { PosterURL.make(image) }

    var displayTitle: String {
        if let title, !title.isEmpty { return title }
        return "Коллекция"
    }

    var releasesCount: Int {
        releaseCount ?? releases?.count ?? 0
    }
}

// MARK: - Расписание

struct ScheduleWeek: Decodable {
    let code: Int?
    let monday: [Release]?
    let tuesday: [Release]?
    let wednesday: [Release]?
    let thursday: [Release]?
    let friday: [Release]?
    let saturday: [Release]?
    let sunday: [Release]?

    /// 0 — понедельник, 6 — воскресенье.
    func releases(forDay index: Int) -> [Release] {
        switch index {
        case 0: return monday ?? []
        case 1: return tuesday ?? []
        case 2: return wednesday ?? []
        case 3: return thursday ?? []
        case 4: return friday ?? []
        case 5: return saturday ?? []
        default: return sunday ?? []
        }
    }
}

// MARK: - Лента (статьи каналов и блогов)

struct FeedArticle: Identifiable, Hashable {
    let id: Int
    let author: String
    let channel: String?
    let title: String
    let text: String
    let imageURL: URL?
    let date: Date?
    let comments: Int

    var dateText: String? {
        guard let date else { return nil }
        return date.formatted(.relative(presentation: .named))
    }
}

// MARK: - Списки закладок

enum BookmarkList: Int, CaseIterable, Identifiable {
    case watching = 1
    case plans = 2
    case completed = 3
    case holdOn = 4
    case dropped = 5

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .watching: return "Смотрю"
        case .plans: return "В планах"
        case .completed: return "Просмотрено"
        case .holdOn: return "Отложено"
        case .dropped: return "Брошено"
        }
    }
}

// MARK: - Утилита: проксирование внешних картинок

extension PosterURL {
    /// Картинки баннеров и аватаров лежат на других хостах Anixart; их тоже гоняем через прокси.
    static func proxied(_ raw: String?) -> URL? {
        make(raw)
    }
}

extension Profile {
    var avatarProxiedURL: URL? {
        for value in [avatarOriginal, avatar] {
            if let value, !value.isEmpty { return PosterURL.make(value) }
        }
        return nil
    }
}
