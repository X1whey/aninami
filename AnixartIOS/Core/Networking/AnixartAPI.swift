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

    /// Отметить просмотренными все серии источника (кнопка «Все серии просмотрены»).
    func markAllWatched(releaseID: Int, sourceID: Int) async throws {
        let response: CodeOnly = try await client.post(
            "episode/watch/\(releaseID)/\(sourceID)", token: TokenStore.read()
        )
        try response.check()
    }

    /// Снять все отметки просмотра у источника.
    func markAllUnwatched(releaseID: Int, sourceID: Int) async throws {
        let response: CodeOnly = try await client.post(
            "episode/unwatch/\(releaseID)/\(sourceID)", token: TokenStore.read()
        )
        try response.check()
    }

    /// История добавления серий: кто, в каком источнике и когда добавил серию.
    func episodeUpdates(releaseID: Int, page: Int) async throws -> [EpisodeUpdateItem] {
        let response: UpdatesEnvelope = try await client.get(
            "episode/updates/\(releaseID)/\(max(0, page))", token: TokenStore.read()
        )
        try response.check()
        return response.content ?? []
    }

    // MARK: - Избранное (Anixart 11.3: GET favorite/add/{id} и favorite/delete/{id})

    func favorites(page: Int) async throws -> [Release] {
        let response: ContentEnvelope<Release> = try await client.get(
            "favorite/all/\(max(0, page))", token: TokenStore.read()
        )
        try response.check()
        return response.content ?? []
    }

    func addFavorite(releaseID: Int) async throws {
        let response: CodeOnly = try await client.get(
            "favorite/add/\(releaseID)", token: TokenStore.read()
        )
        try response.check()
    }

    func removeFavorite(releaseID: Int) async throws {
        let response: CodeOnly = try await client.get(
            "favorite/delete/\(releaseID)", token: TokenStore.read()
        )
        try response.check()
    }

    // MARK: - Аккаунт (ручки auth/* — POST application/x-www-form-urlencoded, как на проверенной странице anixart-web/check)

    func signIn(login: String, password: String) async throws -> String {
        let response: SignInEnvelope = try await client.postForm(
            "auth/signIn", fields: ["login": login, "password": password]
        )
        if let code = response.code, code != 0 { throw AuthError(code: code, isSignIn: true) }
        if let token = response.profileToken?.token, !token.isEmpty { return token }
        if let token = response.token, !token.isEmpty { return token }
        throw APIError.missingToken
    }

    func checkLogin(_ login: String) async throws -> CheckLoginResult {
        let response: CheckLoginEnvelope = try await client.postForm("auth/checkLogin", fields: ["login": login])
        if let code = response.code, code != 0 { throw AuthError(code: code) }
        return CheckLoginResult(
            available: response.available ?? false,
            suggested: response.suggestedLogins ?? []
        )
    }

    /// Запрос на регистрацию: сервер отправляет код на почту и возвращает hash для verify.
    func signUp(login: String, email: String, password: String) async throws -> SignUpResult {
        let response: SignUpEnvelope = try await client.postForm(
            "auth/signUp",
            fields: ["login": login, "email": email, "password": password],
            extraHeaders: ["X-Long-Code": "1"]
        )
        if let code = response.code, code != 0 { throw AuthError(code: code) }
        guard let hash = response.hash, !hash.isEmpty else { throw APIError.invalidResponse }
        return SignUpResult(hash: hash, codeLength: response.codeLength ?? 0)
    }

    /// Подтверждение кода из письма: при успехе сервер сразу возвращает токен.
    func verify(login: String, email: String, password: String, hash: String, code: String) async throws -> String {
        let response: SignInEnvelope = try await client.postForm(
            "auth/verify",
            fields: ["login": login, "email": email, "password": password, "hash": hash, "code": code]
        )
        if let code = response.code, code != 0 { throw AuthError(code: code) }
        if let token = response.profileToken?.token, !token.isEmpty { return token }
        if let token = response.token, !token.isEmpty { return token }
        throw APIError.missingToken
    }

    func resendCode(login: String, email: String, password: String, hash: String) async throws {
        let response: CodeOnly = try await client.postForm(
            "auth/resend",
            fields: ["login": login, "email": email, "password": password, "hash": hash],
            extraHeaders: ["X-Long-Code": "1"]
        )
        try response.check()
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

private struct UpdatesEnvelope: Decodable {
    let code: Int?
    let content: [EpisodeUpdateItem]?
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

struct AuthError: LocalizedError {
    let code: Int
    var isSignIn: Bool = false

    var errorDescription: String? {
        switch code {
        case 2: return isSignIn ? "Неверный логин или почта." : "Неверный логин."
        case 3: return isSignIn ? "Неверный пароль." : "Эта почта не подходит."
        case 4: return "Пароль слишком короткий или содержит недопустимые символы."
        case 5: return "Этот никнейм уже занят."
        case 6: return "Эта почта уже занята."
        case 7: return "Неверный код из письма."
        case 8: return "Код больше не действует. Запроси новый."
        case 9: return "Запрос устарел. Начни регистрацию заново."
        case 10: return "Эта почта не принимается, попробуй другую."
        case 11: return "Слишком много регистраций с этого устройства."
        case 401: return "Нужно войти в аккаунт."
        default: return "Сервер вернул код \(code)."
        }
    }
}

struct CheckLoginResult {
    let available: Bool
    let suggested: [String]
}

struct SignUpResult {
    let hash: String
    let codeLength: Int
}

private struct CheckLoginEnvelope: Decodable {
    let code: Int?
    let available: Bool?
    let suggestedLogins: [String]?
}

private struct SignUpEnvelope: Decodable {
    let code: Int?
    let hash: String?
    let codeLength: Int?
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
