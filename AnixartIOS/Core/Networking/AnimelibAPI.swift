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

    private static var cachedServers: [String: String]?

    /// Адреса видеосерверов Animelib из /constants. У main путь начинается с /.аs/.
    static func videoServers() async -> [String: String] {
        if let cached = cachedServers { return cached }
        let fallback = [
            "main": "https://video1.cdnlibs.org/.%D0%B0s/",
            "secondary_1": "https://video2.cdnlibs.org/",
            "secondary_2": "https://video1.imglib.info/"
        ]
        if let url = URL(string: base + "/constants?fields[]=videoServers"),
           let obj = try? await get(url, auth: false),
           let data = (obj as? [String: Any])?["data"] as? [String: Any],
           let list = data["videoServers"] as? [[String: Any]] {
            var map: [String: String] = [:]
            for item in list {
                if let id = item["id"] as? String, let u = item["url"] as? String, !u.isEmpty { map[id] = u }
            }
            if !map.isEmpty {
                cachedServers = map
                return map
            }
        }
        return fallback
    }

    private static func normalized(_ s: String) -> String {
        let lower = s.lowercased().replacingOccurrences(of: "ё", with: "е")
        let parts = lower.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        return parts.joined(separator: " ")
    }

    private static var episodeCache: [String: [ReleaseEpisode]] = [:]
    private static var animeEpisodesCache: [Int: [ReleaseEpisode]] = [:]
    private static var streamCache: [String: (stream: PreparedStream, at: Date)] = [:]

    private static func cacheKey(_ title: String, _ original: String?) -> String {
        normalized(title) + "|" + normalized(original ?? "")
    }

    private static func savedAnimeID(_ key: String) -> Int? {
        let value = UserDefaults.standard.integer(forKey: "animelib.anime.\(key)")
        return value > 0 ? value : nil
    }

    private static func saveAnimeID(_ key: String, _ id: Int) {
        UserDefaults.standard.set(id, forKey: "animelib.anime.\(key)")
    }

    /// Серии тайтла в виде обычных эпизодов Aninami: position = номер серии.
    /// Найденный тайтл Animelib запоминается навсегда, чтобы список открывался одним запросом.
    static func episodes(title: String, originalTitle: String? = nil) async throws -> [ReleaseEpisode] {
        let key = cacheKey(title, originalTitle)
        if let cached = episodeCache[key], !cached.isEmpty { return cached }
        if let animeID = savedAnimeID(key), let eps = try? await listCached(animeID: animeID), !eps.isEmpty {
            episodeCache[key] = eps
            return eps
        }
        var queries: [String] = []
        for q in [title, originalTitle ?? ""] {
            let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty, !queries.contains(t) { queries.append(t) }
        }
        var candidates: [(id: Int, score: Int)] = []
        var seen = Set<Int>()
        // Оба названия ищем параллельно.
        await withTaskGroup(of: (Int, Int)?.self) { group in
            for q in queries {
                group.addTask {
                    var comps = URLComponents(string: base + "/anime")!
                    comps.queryItems = [URLQueryItem(name: "q", value: q)]
                    guard let url = comps.url, let obj = try? await get(url, auth: false) else { return nil }
                    let list = ((obj as? [String: Any])?["data"] as? [[String: Any]]) ?? []
                    let needle = normalized(q)
                    var found: [(Int, Int)] = []
                    var localSeen = Set<Int>()
                    for item in list {
                        guard let id = item["id"] as? Int, !localSeen.contains(id) else { continue }
                        let names = [item["rus_name"], item["name"], item["eng_name"]]
                            .compactMap { $0 as? String }.map(normalized).filter { !$0.isEmpty }
                        var score = 0
                        if names.contains(needle) {
                            score = 100
                        } else if names.contains(where: { $0.hasPrefix(needle + " ") || $0.contains(needle) }) {
                            score = 60
                        } else if names.contains(where: { needle.hasPrefix($0) || $0.hasPrefix(needle) }) {
                            score = 35
                        } else {
                            score = 10
                        }
                        let raw = names.joined(separator: " ")
                        if raw.contains("обзор") || raw.contains("рекап") || raw.contains("recap") || raw.contains("за минут") {
                            score -= 45
                        }
                        if raw.contains("фильм") || raw.contains("movie") { score -= 10 }
                        if let eps = item["episodes_count"] as? Int, eps == 0 { score -= 30 }
                        localSeen.insert(id)
                        found.append((id, score))
                    }
                    return found.max(by: { $0.1 < $1.1 })
                }
            }
            for await item in group {
                guard let item, !seen.contains(item.0) else { continue }
                seen.insert(item.0)
                candidates.append(item)
            }
        }
        for c in candidates.sorted(by: { $0.score > $1.score }) {
            if let eps = try? await listCached(animeID: c.id), !eps.isEmpty {
                saveAnimeID(key, c.id)
                episodeCache[key] = eps
                return eps
            }
        }
        throw AnimelibError.notFound
    }

    private static func listCached(animeID: Int) async throws -> [ReleaseEpisode] {
        if let cached = animeEpisodesCache[animeID], !cached.isEmpty { return cached }
        let eps = try await episodeList(animeID: animeID)
        animeEpisodesCache[animeID] = eps
        return eps
    }

    private static func episodeList(animeID: Int) async throws -> [ReleaseEpisode] {
        var comps = URLComponents(string: base + "/episodes")!
        comps.queryItems = [URLQueryItem(name: "anime_id", value: String(animeID))]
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
        return result.sorted { $0.position < $1.position }
    }

    /// Прямые ссылки на серию из плеера Animelib (качества 360..2160).
    static func stream(episodeID: Int, preferredTeam: String? = nil) async throws -> PreparedStream {
        guard AnimelibTokenStore.token != nil else { throw AnimelibError.notLoggedIn }
        let cacheID = "\(episodeID)|\(preferredTeam ?? "")"
        if let hit = streamCache[cacheID], Date().timeIntervalSince(hit.at) < 600 {
            return hit.stream
        }
        guard let url = URL(string: base + "/episodes/\(episodeID)?") else { throw AnimelibError.empty }
        let obj = try await get(url)
        let data = (obj as? [String: Any])?["data"] as? [String: Any]
        let players = (data?["players"] as? [[String: Any]]) ?? []
        let own = players.filter {
            (($0["player"] as? String) ?? "") == "Animelib" && ($0["video"] as? [String: Any]) != nil
        }
        guard !own.isEmpty else { throw AnimelibError.empty }
        func teamName(_ p: [String: Any]) -> String {
            ((p["team"] as? [String: Any])?["name"] as? String) ?? ""
        }
        var chosen: [String: Any]?
        if let preferredTeam, !preferredTeam.isEmpty {
            let want = normalized(preferredTeam)
            chosen = own.first(where: { normalized(teamName($0)) == want })
                ?? own.first(where: { normalized(teamName($0)).contains(want) || want.contains(normalized(teamName($0))) })
        }
        if chosen == nil {
            chosen = own.first(where: { teamName($0) == "AniLibria.TV" }) ?? own[0]
        }
        guard let preferred = chosen else { throw AnimelibError.empty }
        let servers = await videoServers()
        let domain = (preferred["video_domain"] as? String) ?? "main"
        var host = servers[domain] ?? servers["main"] ?? "https://video1.cdnlibs.org/.%D0%B0s/"
        while host.hasSuffix("/") { host.removeLast() }
        let qualities = ((preferred["video"] as? [String: Any])?["quality"] as? [[String: Any]]) ?? []
        var out: [PlayableQuality] = []
        for q in qualities {
            guard let href = q["href"] as? String, !href.isEmpty else { continue }
            let h: Int
            if let v = q["quality"] as? Int { h = v }
            else if let s = q["quality"] as? String, let v = Int(s) { h = v }
            else { continue }
            let link: String
            if href.hasPrefix("http") {
                link = href
            } else {
                link = host + (href.hasPrefix("/") ? href : "/" + href)
            }
            guard let u = URL(string: link) else { continue }
            out.append(PlayableQuality(id: "\(h)", height: h, url: u))
        }
        guard !out.isEmpty else { throw AnimelibError.empty }
        out.sort { $0.height > $1.height }
        let result = PreparedStream(
            pageURL: url,
            qualities: out,
            headers: [
                "User-Agent": siteUA,
                "Referer": "https://animelib.org/",
                "Origin": "https://animelib.org"
            ]
        )
        streamCache[cacheID] = (result, Date())
        return result
    }
}
