import Foundation

enum APIError: LocalizedError {
    case invalidResponse
    case httpStatus(Int)
    case apiCode(Int)
    case missingToken
    case emptyResponse
    case decodingFailed

    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "Некорректный ответ сервера."
        case .httpStatus(let code): return "Ошибка сервера: HTTP \(code)."
        case .apiCode(let code): return "Сервер вернул код \(code)."
        case .missingToken: return "Сервер не вернул токен авторизации."
        case .emptyResponse: return "Сервер вернул пустой ответ."
        case .decodingFailed: return "Не удалось прочитать ответ сервера."
        }
    }
}

struct APIClient {
    static let baseURL = URL(string: "https://api-s.anixsekai.com/")!
    static let apiVersion = "v2"
    // Голос за комментарий сервер принимает только с полным UA мобильного Anixart:
    // с "Anixart/11.0" и с урезанным "AnixartApp/10.0-26090418" он отвечает code 1.
    static let userAgent = "AnixartApp/10.0-26090418 (Android 14; SDK 34; arm64-v8a; Xiaomi 23049PCD8G; ru)"

    var session: URLSession = .shared

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decodingFailed
        }
    }

    func get<T: Decodable>(_ path: String, query: [URLQueryItem] = [], token: String? = nil) async throws -> T {
        let data = try await getData(path, query: query, token: token)
        return try APIClient.decode(T.self, from: data)
    }

    /// Сырые данные GET-ответа (когда ответ бывает без обёртки).
    func getData(_ path: String, query: [URLQueryItem] = [], token: String? = nil) async throws -> Data {
        var items = query
        if let token { items.append(URLQueryItem(name: "token", value: token)) }
        let request = try makeRequest(path, method: "GET", query: items)
        return try await executeData(request)
    }

    func post<T: Decodable>(_ path: String, body: Data? = nil, query: [URLQueryItem] = [], token: String? = nil) async throws -> T {
        let data = try await postData(path, body: body, query: query, token: token)
        return try APIClient.decode(T.self, from: data)
    }

    func postData(_ path: String, body: Data? = nil, query: [URLQueryItem] = [], token: String? = nil) async throws -> Data {
        var items = query
        if let token { items.append(URLQueryItem(name: "token", value: token)) }
        var request = try makeRequest(path, method: "POST", query: items)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let body {
            request.httpBody = body
        }
        return try await executeData(request)
    }

    func postJSON<T: Decodable, B: Encodable>(_ path: String, body: B, query: [URLQueryItem] = [], token: String? = nil) async throws -> T {
        let data = try JSONEncoder().encode(body)
        return try await post(path, body: data, query: query, token: token)
    }

    /// POST с телом application/x-www-form-urlencoded: так работают ручки auth/*.
    func postForm<T: Decodable>(_ path: String, fields: [String: String], extraHeaders: [String: String] = [:]) async throws -> T {
        var request = try makeRequest(path, method: "POST", query: [])
        let body = fields.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
        print("[Aninami] POST \(path) form, \(body.count) bytes")
        request.httpBody = body.data(using: .utf8)
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        for (key, value) in extraHeaders { request.setValue(value, forHTTPHeaderField: key) }
        let data = try await executeData(request)
        print("[Aninami] \(path) -> \(String(data: data, encoding: .utf8) ?? "<binary>")")
        return try APIClient.decode(T.self, from: data)
    }

    private func makeRequest(_ path: String, method: String, query: [URLQueryItem]) throws -> URLRequest {
        let trimmed = path.hasPrefix("/") ? String(path.dropFirst()) : path
        guard var components = URLComponents(url: APIClient.baseURL.appendingPathComponent(trimmed), resolvingAgainstBaseURL: false) else {
            throw APIError.invalidResponse
        }
        if !query.isEmpty {
            components.queryItems = (components.queryItems ?? []) + query
        }
        guard let url = components.url else { throw APIError.invalidResponse }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(APIClient.apiVersion, forHTTPHeaderField: "API-Version")
        request.setValue(APIClient.userAgent, forHTTPHeaderField: "User-Agent")
        return request
    }

    private func executeData(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        if http.statusCode == 401 {
            TokenStore.delete()
            await MainActor.run {
                NotificationCenter.default.post(name: .anixartSessionExpired, object: nil)
            }
        }
        guard (200..<300).contains(http.statusCode) else { throw APIError.httpStatus(http.statusCode) }
        guard !data.isEmpty else { throw APIError.emptyResponse }
        return data
    }
}
