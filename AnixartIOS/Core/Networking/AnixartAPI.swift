import Foundation

/// Ручки API Anixart. Пути, тела запросов и разбор ответов взяты из рабочего anixart-web:
/// X1whey/anixart-web (js/app.js), там они проверены на живом сервере.
struct AnixartAPI {
    var client = APIClient()

    // MARK: - Каталог и поиск

    /// filter/{page} POST {sort}: 1 популярное, 3 рейтинг, 4 новинки, 5 обновления.
    func catalog(page: Int, sort: Int = 1) async throws -> [Release] {
        struct Body: Encodable { let sort: Int }
        let response: ContentEnvelope<Release> = try await client.postJSON(
            "filter/\(max(0, page))", body: Body(sort: sort), token: TokenStore.read()
        )
        try response.check()
        return response.content ?? []
    }

    /// search/releases/{page} POST {query} -> content (как в anixart-web).
    func search(query: String, page: Int) async throws -> [Release] {
        struct Body: Encodable { let query: String }
        let response: SearchEnvelope = try await client.postJSON(
            "search/releases/\(max(0, page))",
            body: Body(query: query),
            token: TokenStore.read()
        )
        try response.check()
        return response.content ?? response.releases ?? []
    }

    /// release/{id} -> release (без extended_mode, как в anixart-web).
    func release(id: Int) async throws -> Release {
        let response: ReleaseEnvelope = try await client.get(
            "release/\(id)",
            token: TokenStore.read()
        )
        try response.check()
        guard let release = response.release else { throw APIError.invalidResponse }
        return release
    }

    // MARK: - Озвучки, источники, серии

    func types(releaseID: Int) async throws -> [ReleaseType] {
        let response: TypesEnvelope = try await client.get("episode/\(releaseID)", token: TokenStore.read())
        try response.check()
        return response.types ?? []
    }

    func sources(releaseID: Int, typeID: Int) async throws -> [ReleaseSource] {
        let response: SourcesEnvelope = try await client.get("episode/\(releaseID)/\(typeID)", token: TokenStore.read())
        try response.check()
        return response.sources ?? []
    }

    func episodes(releaseID: Int, typeID: Int, sourceID: Int) async throws -> [ReleaseEpisode] {
        let response: EpisodesEnvelope = try await client.get(
            "episode/\(releaseID)/\(typeID)/\(sourceID)", token: TokenStore.read()
        )
        try response.check()
        return (response.episodes ?? []).filter { $0.position > 0 }
    }

    func target(releaseID: Int, sourceID: Int, position: Int) async throws -> EpisodeTarget {
        let response: TargetEnvelope = try await client.get(
            "episode/target/\(releaseID)/\(sourceID)/\(position)", token: TokenStore.read()
        )
        try response.check()
        guard let episode = response.episode else { throw APIError.invalidResponse }
        return episode
    }

    func markWatched(releaseID: Int, sourceID: Int, position: Int) async throws {
        let response: CodeOnly = try await client.post(
            "episode/watch/\(releaseID)/\(sourceID)/\(position)", token: TokenStore.read()
        )
        try response.check()
    }

    func markUnwatched(releaseID: Int, sourceID: Int, position: Int) async throws {
        let response: CodeOnly = try await client.post(
            "episode/unwatch/\(releaseID)/\(sourceID)/\(position)", token: TokenStore.read()
        )
        try response.check()
    }

    // MARK: - Избранное (как в anixart-web: POST favorite/add и favorite/remove с release_id)

    func favorites(page: Int) async throws -> [Release] {
        let response: ContentEnvelope<Release> = try await client.get(
            "favorite/all/\(max(0, page))", token: TokenStore.read()
        )
        try response.check()
        return response.content ?? []
    }

    func addFavorite(releaseID: Int) async throws {
        let response: CodeOnly = try await client.postJSON(
            "favorite/add", body: ReleaseIDBody(releaseID: releaseID), token: TokenStore.read()
        )
        try response.check()
    }

    func removeFavorite(releaseID: Int) async throws {
        let response: CodeOnly = try await client.postJSON(
            "favorite/remove", body: ReleaseIDBody(releaseID: releaseID), token: TokenStore.read()
        )
        try response.check()
    }

    // MARK: - Аккаунт (как в anixart-web: POST JSON auth/signIn {login, password})

    func signIn(login: String, password: String) async throws -> String {
        struct Body: Encodable {
            let login: String
            let password: String
        }
        let response: SignInEnvelope = try await client.postJSON(
            "auth/signIn", body: Body(login: login, password: password)
        )
        if let code = response.code, code != 0 {
            let message: String
            switch code {
            case 2: message = "Неверный логин."
            case 3: message = "Неверный пароль."
            default: message = response.detail ?? response.error ?? "Не удалось войти."
            }
            throw NSError(domain: "AninamiAuth", code: code, userInfo: [NSLocalizedDescriptionKey: message])
        }
        if let token = response.token, !token.isEmpty { return token }
        if let token = response.profileToken?.token, !token.isEmpty { return token }
        if let message = response.detail ?? response.error, !message.isEmpty {
            throw NSError(domain: "AninamiAuth", code: -1, userInfo: [NSLocalizedDescriptionKey: message])
        }
        throw APIError.missingToken
    }

    /// profile/info -> profile или сам объект профиля в корне (в anixart-web: d.profile || d).
    func profileInfo(token: String) async throws -> Profile {
        let data = try await client.getData("profile/info", token: token)
        if let envelope = try? APIClient.decode(ProfileEnvelope.self, from: data) {
            if let code = envelope.code, code != 0 { throw APIError.apiCode(code) }
            if let profile = envelope.profile { return profile }
        }
        return try APIClient.decode(Profile.self, from: data)
    }
}

// MARK: - Конверты ответов

private struct ReleaseIDBody: Encodable {
    let releaseID: Int
    enum CodingKeys: String, CodingKey { case releaseID = "release_id" }
}

private struct ContentEnvelope<T: Decodable>: Decodable {
    let code: Int?
    let content: [T]?
    func check() throws {
        if let code, code != 0 { throw APIError.apiCode(code) }
    }
}

private struct SearchEnvelope: Decodable {
    let code: Int?
    let content: [Release]?
    let releases: [Release]?
    func check() throws {
        if let code, code != 0 { throw APIError.apiCode(code) }
    }
}

private struct ReleaseEnvelope: Decodable {
    let code: Int?
    let release: Release?
    func check() throws {
        if let code, code != 0 { throw APIError.apiCode(code) }
    }
}

private struct TypesEnvelope: Decodable {
    let code: Int?
    let types: [ReleaseType]?
    func check() throws {
        if let code, code != 0 { throw APIError.apiCode(code) }
    }
}

private struct SourcesEnvelope: Decodable {
    let code: Int?
    let sources: [ReleaseSource]?
    func check() throws {
        if let code, code != 0 { throw APIError.apiCode(code) }
    }
}

private struct EpisodesEnvelope: Decodable {
    let code: Int?
    let episodes: [ReleaseEpisode]?
    func check() throws {
        if let code, code != 0 { throw APIError.apiCode(code) }
    }
}

private struct TargetEnvelope: Decodable {
    let code: Int?
    let episode: EpisodeTarget?
    func check() throws {
        if let code, code != 0 { throw APIError.apiCode(code) }
    }
}

private struct CodeOnly: Decodable {
    let code: Int?
    func check() throws {
        if let code, code != 0 { throw APIError.apiCode(code) }
    }
}

private struct SignInEnvelope: Decodable {
    let code: Int?
    let detail: String?
    let error: String?
    let token: String?
    let profileToken: ProfileTokenDTO?
}

private struct ProfileTokenDTO: Decodable {
    let token: String?
}

private struct ProfileEnvelope: Decodable {
    let code: Int?
    let profile: Profile?
    func check() throws {
        if let code, code != 0 { throw APIError.apiCode(code) }
    }
}
