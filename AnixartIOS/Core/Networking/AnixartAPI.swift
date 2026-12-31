import Foundation

/// Ручки Anixart v11.3, восстановленные из Retrofit-интерфейсов APK.
struct AnixartAPI {
    var client = APIClient()

    // MARK: - Каталог и поиск

    func catalog(page: Int, sort: Int = 1) async throws -> [Release] {
        struct Body: Encodable { let sort: Int }
        let response: ContentEnvelope<Release> = try await client.postJSON(
            "filter/\(max(0, page))", body: Body(sort: sort), token: TokenStore.read()
        )
        try response.check()
        return response.content ?? []
    }

    func search(query: String, page: Int) async throws -> [Release] {
        struct Body: Encodable {
            let query: String
            let searchBy: Int
        }
        let response: SearchEnvelope = try await client.postJSON(
            "search/releases/\(max(0, page))",
            body: Body(query: query, searchBy: 0),
            token: TokenStore.read()
        )
        try response.check()
        return response.releases ?? []
    }

    func release(id: Int) async throws -> Release {
        let response: ReleaseEnvelope = try await client.get(
            "release/\(id)",
            query: [URLQueryItem(name: "extended_mode", value: "true")],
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

    // MARK: - Избранное

    func favorites(page: Int) async throws -> [Release] {
        let response: ContentEnvelope<Release> = try await client.get(
            "favorite/all/\(max(0, page))", token: TokenStore.read()
        )
        try response.check()
        return response.content ?? []
    }

    func addFavorite(releaseID: Int) async throws {
        let response: CodeOnly = try await client.get("favorite/add/\(releaseID)", token: TokenStore.read())
        try response.check()
    }

    func removeFavorite(releaseID: Int) async throws {
        let response: CodeOnly = try await client.get("favorite/delete/\(releaseID)", token: TokenStore.read())
        try response.check()
    }

    // MARK: - Аккаунт

    func signIn(login: String, password: String) async throws -> String {
        let response: SignInEnvelope = try await client.postForm(
            "auth/signIn", fields: ["login": login, "password": password]
        )
        if let code = response.code, code != 0 {
            switch code {
            case 2: throw NSError(domain: "AnixartAuth", code: 2, userInfo: [NSLocalizedDescriptionKey: "Неверный логин."])
            case 3: throw NSError(domain: "AnixartAuth", code: 3, userInfo: [NSLocalizedDescriptionKey: "Неверный пароль."])
            default: throw APIError.apiCode(code)
            }
        }
        guard let token = response.profileToken?.token, !token.isEmpty else { throw APIError.missingToken }
        return token
    }

    func profileInfo(token: String) async throws -> Profile {
        let response: ProfileEnvelope = try await client.get("profile/info", token: token)
        try response.check()
        guard let profile = response.profile else { throw APIError.invalidResponse }
        return profile
    }
}

// MARK: - Конверты ответов

private struct ContentEnvelope<T: Decodable>: Decodable {
    let code: Int?
    let content: [T]?
    func check() throws {
        if let code, code != 0 { throw APIError.apiCode(code) }
    }
}

private struct SearchEnvelope: Decodable {
    let code: Int?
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
