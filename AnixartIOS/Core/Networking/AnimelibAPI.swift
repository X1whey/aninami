import Foundation
import Security

/// Токен аккаунта Animelib (hapi.hentaicdn.org) лежит в Keychain отдельно от Anixart.
enum AnimelibTokenStore {
    private static let service = "io.github.x1whey.anixartios"
    private static let account = "animelib_token"

    static var token: String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ token: String) {
        let data = Data(token.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

enum AnimelibError: LocalizedError {
    case notLoggedIn
    case notFound
    case empty

    var errorDescription: String? {
        switch self {
        case .notLoggedIn: return "Войдите в аккаунт Animelib в настройках."
        case .notFound: return "Аниме не найдено на Animelib."
        case .empty: return "Animelib не вернул ссылку на видео."
        }
    }
}

/// Источник Animelib: поиск тайтла, серии и прямые mp4 из плеера Animelib.
/// Работает только с токеном аккаунта: без входа api отдаёт один Kodik.
enum AnimelibAPI {
    static let sourceID = -9001
    static let sourceName = "Animelib"
    private static let base = "https://hapi.hentaicdn.org/api"
    private static let siteUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    private static func request(_ url: URL, auth: Bool = true) -> URLRequest {
        var req = URLRequest(url: url)
        req.setValue("5", forHTTPHeaderField: "Site-Id")
        req.setValue(siteUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://animelib.org/", forHTTPHeaderField: "Referer")
        req.setValue("https://animelib.org", forHTTPHeaderField: "Origin")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        if auth, let token = AnimelibTokenStore.token {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        req.timeoutInterval = 15
        return req
    }

    private static func get(_ url: URL, auth: Bool = true) async throws -> Any {
        let (data, resp) = try await URLSession.shared.data(for: request(url, auth: auth))
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            throw AnimelibError.empty
        }
        return try JSONSerialization.jsonObject(with: data)
    }

    /// Находит id тайтла на Animelib по названию из Anixart.
    static func animeID(title: String) async throws -> Int {
        var comps = URLComponents(string: base + "/anime")!
        comps.queryItems = [URLQueryItem(name: "q", value: title)]
        guard let url = comps.url else { throw AnimelibError.notFound }
        let obj = try await get(url, auth: false)
        let list = ((obj as? [String: Any])?["data"] as? [[String: Any]]) ?? []
        let needle = title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        func names(_ item: [String: Any]) -> [String] {
            [item["rus_name"], item["name"], item["eng_name"]].compactMap { $0 as? String }.map { $0.lowercased() }
        }
        if let exact = list.first(where: { names($0).contains(needle) }), let id = exact["id"] as? Int {
            return id
        }
        if let prefix = list.first(where: { item in names(item).contains(where: { $0.hasPrefix(needle) || needle.hasPrefix($0) }) }),
           let id = prefix["id"] as? Int {
            return id
        }
        if let first = list.first, let id = first["id"] as? Int {
            return id
        }
        throw AnimelibError.notFound
    }

    /// Серии тайтла в виде обычных эпизодов Aninami: position = номер серии.
    static func episodes(title: String) async throws -> [ReleaseEpisode] {
        let aid = try await animeID(title: title)
        var comps = URLComponents(string: base + "/episodes")!
        comps.queryItems = [URLQueryItem(name: "anime_id", value: String(aid))]
        guard let url = comps.url else { throw AnimelibError.notFound }
        let obj = try await get(url, auth: false)
        let list = ((obj as? [String: Any])?["data"] as? [[String: Any]]) ?? []
        var result: [ReleaseEpisode] = []
        for item in list {
            guard let id = item["id"] as? Int else { continue }
            let number = (item["number"] as? String) ?? ""
            guard let pos = Int(number), pos > 0 else { continue }
            if result.contains(where: { $0.position == pos }) { continue }
            result.append(ReleaseEpisode(
                position: pos,
                name: item["name"] as? String,
                url: "animelib://episode/\(id)",
                iframe: false,
                quality: nil,
                isWatched: nil,
                playbackPosition: nil
            ))
        }
        guard !result.isEmpty else { throw AnimelibError.notFound }
        return result.sorted { $0.position < $1.position }
    }

    /// Прямые ссылки на серию из плеера Animelib (качества 360..2160).
    static func stream(episodeID: Int) async throws -> PreparedStream {
        guard AnimelibTokenStore.token != nil else { throw AnimelibError.notLoggedIn }
        guard let url = URL(string: base + "/episodes/\(episodeID)?") else { throw AnimelibError.empty }
        let obj = try await get(url)
        let data = (obj as? [String: Any])?["data"] as? [String: Any]
        let players = (data?["players"] as? [[String: Any]]) ?? []
        let own = players.filter { (($0["player"] as? String) ?? "") == "Animelib" && $0["video"] != nil }
        guard !own.isEmpty else { throw AnimelibError.empty }
        let preferred = own.first(where: { (($0["team"] as? [String: Any])?["name"] as? String) == "AniLibria.TV" }) ?? own[0]
        let domain = (preferred["video_domain"] as? String) ?? "secondary_2"
        let host: String
        switch domain {
        case "main": host = "https://video1.cdnlibs.org"
        case "secondary_1": host = "https://video2.cdnlibs.org"
        default: host = "https://video1.imglib.info"
        }
        let qualities = ((preferred["video"] as? [String: Any])?["quality"] as? [[String: Any]]) ?? []
        var out: [PlayableQuality] = []
        for q in qualities {
            guard let href = q["href"] as? String, let h = q["quality"] as? Int else { continue }
            let link = host + (href.hasPrefix("/") ? href : "/" + href)
            guard let u = URL(string: link) else { continue }
            out.append(PlayableQuality(id: "\(h)", height: h, url: u))
        }
        guard !out.isEmpty else { throw AnimelibError.empty }
        out.sort { $0.height > $1.height }
        return PreparedStream(
            pageURL: url,
            qualities: out,
            headers: [
                "User-Agent": siteUA,
                "Referer": "https://animelib.org/",
                "Origin": "https://animelib.org"
            ]
        )
    }
}
