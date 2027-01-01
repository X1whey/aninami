import Foundation

/// Ручки для вкладок «Обзор», «Закладки», «Лента».
/// Пути взяты из разобранного APK Anixart 11.3 (network/api/*Api.java).
extension AnixartAPI {

    // MARK: - Расписание (ScheduleApi: GET schedule)

    func scheduleWeek() async throws -> ScheduleWeek {
        let response: ScheduleWeek = try await client.get("schedule", token: TokenStore.read())
        if let code = response.code, code != 0 { throw APIError.apiCode(code) }
        return response
    }

    // MARK: - Обзор (DiscoverApi: GET discover/hub)

    func discoverHub() async throws -> DiscoverHub {
        let response: DiscoverHub = try await client.get("discover/hub", token: TokenStore.read())
        if let code = response.code, code != 0 { throw APIError.apiCode(code) }
        return response
    }

    /// Полный список «Смотрят сейчас» по страницам (DiscoverApi: POST discover/watching/{page}).
    func watching(page: Int) async throws -> [Release] {
        let response: ExtraEnvelope<Release> = try await client.post(
            "discover/watching/\(max(0, page))", token: TokenStore.read()
        )
        try response.check()
        return response.content ?? []
    }

    // MARK: - Фильтр (FilterApi: POST filter/{page})

    struct FilterParameters: Encodable {
        var sort: Int = 1
        var genres: [String]?
        var statusID: Int?

        enum CodingKeys: String, CodingKey {
            case sort, genres
            case statusID = "status_id"
        }
    }

    func filtered(page: Int, parameters: FilterParameters) async throws -> [Release] {
        let response: ExtraEnvelope<Release> = try await client.postJSON(
            "filter/\(max(0, page))", body: parameters, token: TokenStore.read()
        )
        try response.check()
        return response.content ?? []
    }

    // MARK: - Коллекции (CollectionApi)

    func collections(page: Int) async throws -> [AniCollection] {
        let response: ExtraEnvelope<AniCollection> = try await client.get(
            "collection/all/\(max(0, page))", token: TokenStore.read()
        )
        try response.check()
        return response.content ?? []
    }

    func collectionReleases(id: Int, page: Int) async throws -> [Release] {
        let response: ExtraEnvelope<Release> = try await client.get(
            "collection/\(id)/releases/\(max(0, page))", token: TokenStore.read()
        )
        try response.check()
        return response.content ?? []
    }

    // MARK: - Закладки: списки профиля (ProfileListApi)

    func list(status: Int, page: Int) async throws -> [Release] {
        let response: ExtraEnvelope<Release> = try await client.get(
            "profile/list/all/\(status)/\(max(0, page))", token: TokenStore.read()
        )
        try response.check()
        return response.content ?? []
    }

    func addToList(status: Int, releaseID: Int) async throws {
        let response: ExtraCode = try await client.get(
            "profile/list/add/\(status)/\(releaseID)", token: TokenStore.read()
        )
        try response.check()
    }

    func removeFromList(status: Int, releaseID: Int) async throws {
        let response: ExtraCode = try await client.get(
            "profile/list/delete/\(status)/\(releaseID)", token: TokenStore.read()
        )
        try response.check()
    }

    // MARK: - Лента (FeedApi: GET feed/all/{page}) — статьи каналов и блогов

    func feed(page: Int) async throws -> [FeedArticle] {
        let data = try await client.getData("feed/all/\(max(0, page))", token: TokenStore.read())
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError.invalidResponse
        }
        if let code = root["code"] as? Int, code != 0 { throw APIError.apiCode(code) }
        let content = root["content"] as? [[String: Any]] ?? []
        return content.compactMap { Self.parseArticle($0) }
    }

    private static func parseArticle(_ dict: [String: Any]) -> FeedArticle? {
        guard let id = dict["id"] as? Int else { return nil }

        let authorDict = dict["author"] as? [String: Any]
        var author = authorDict?["login"] as? String ?? "Аноним"
        if let name = authorDict?["name"] as? String, !name.isEmpty { author = name }

        var channelName: String?
        if let channel = dict["channel"] as? [String: Any] {
            channelName = channel["name"] as? String ?? channel["title"] as? String
            if channelName?.isEmpty == true { channelName = nil }
        }

        var strings: [String] = []
        var image: String?
        if let payload = dict["payload"] {
            collectStrings(payload, into: &strings)
            image = collectImage(payload)
        }

        let title = strings.first ?? "Статья"
        let text = strings.dropFirst().first(where: { $0 != title }) ?? ""

        let date: Date?
        if let ts = dict["creation_date"] as? Double, ts > 0 {
            date = Date(timeIntervalSince1970: ts)
        } else if let ts = dict["creation_date"] as? Int, ts > 0 {
            date = Date(timeIntervalSince1970: Double(ts))
        } else {
            date = nil
        }

        return FeedArticle(
            id: id,
            author: author,
            channel: channelName,
            title: title,
            text: text,
            imageURL: PosterURL.make(image),
            date: date,
            comments: dict["comment_count"] as? Int ?? 0
        )
    }

    private static let skippedKeys: Set<String> = [
        "id", "type", "version", "align", "color", "size", "weight", "style",
        "position", "block_count", "width", "height", "duration", "is_collapse_available",
        "is_expand_available"
    ]

    private static func collectStrings(_ value: Any, into out: inout [String], depth: Int = 0) {
        guard depth < 12, out.count < 12 else { return }
        if let string = value as? String {
            let cleaned = string.trimmingCharacters(in: .whitespacesAndNewlines)
            if cleaned.count >= 2, !cleaned.hasPrefix("http"), !out.contains(cleaned) {
                out.append(cleaned)
            }
            return
        }
        if let array = value as? [Any] {
            for item in array { collectStrings(item, into: &out, depth: depth + 1) }
            return
        }
        if let dict = value as? [String: Any] {
            // Сначала поля с человеческим текстом, потом остальные.
            let preferred = ["text", "title", "content", "description", "caption", "url_text"]
            let keys = preferred.filter { dict[$0] != nil } + dict.keys.filter { !preferred.contains($0) }
            for key in keys where !skippedKeys.contains(key) {
                collectStrings(dict[key] as Any, into: &out, depth: depth + 1)
            }
        }
    }

    private static func collectImage(_ value: Any, depth: Int = 0) -> String? {
        guard depth < 12 else { return nil }
        if let dict = value as? [String: Any] {
            for key in ["image", "image_url", "preview", "cover", "poster", "src"] {
                if let raw = dict[key] as? String, raw.hasPrefix("http") { return raw }
            }
            for key in ["data", "blocks", "content"] {
                if let nested = dict[key], let found = collectImage(nested, depth: depth + 1) { return found }
            }
        }
        if let array = value as? [Any] {
            for item in array {
                if let found = collectImage(item, depth: depth + 1) { return found }
            }
        }
        return nil
    }
}

// MARK: - Внутренние конверты

private struct ExtraEnvelope<T: Decodable>: Decodable {
    let code: Int?
    let content: [T]?

    func check() throws {
        if let code, code != 0 { throw APIError.apiCode(code) }
    }
}

private struct ExtraCode: Decodable {
    let code: Int?

    func check() throws {
        if let code, code != 0 { throw APEError.apiCode(code) }
    }
}
