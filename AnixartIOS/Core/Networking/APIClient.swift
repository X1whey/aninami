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
        case .apiCode(let code): return "Anixart API вернул код \(code)."
        case .missingToken: return "Сервер не вернул токен авторизации."
        case .emptyResponse: return "Сервер вернул пустой ответ."
        case .decodingFailed: return "Не удалось прочитать ответ сервера."
        }
    }
}

struct APIClient {
    static let baseURL = URL(string: "https://api-s.anixsekai.com/")!
    static let apiVersion = "v2"
    static let userAgent = "Anixart/11.0"

    var session: URLSession = .shared

    func get<T: Decodable>(_ path: String, query: [URLQueryItem] = [], token: String? = nil) async throws -> T {
        var items = query
        if let token { items.append(URLQueryItem(name: "token", value: token)) }
        let request = try makeRequest(path, method: "GET", query: items)
        return try await execute(request)
    }

    func post<T: Decodable>(_ path: String, body: Data? = nil, query: [URLQueryItem] = [], token: String? = nil) async throws -> T {
        var items = query
        if let token { items.append(URLQueryItem(name: "token", value: token)) }
        var request = try makeRequest(path, method: "POST", query: items)
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return try await execute(request)
    }

    func postJSON<T: Decodable, B: Encodable>(_ path: String, body: B, query: [URLQueryItem] = [], token: String? = nil) async throws -> T {
        let data = try JSONEncoder().encode(body)
        return try await post(path, body: data, query: query, token: token)
    }

    func postForm<T: Decodable>(_ path: String, fields: [String: String]) async throws -> T {
        var request = try makeRequest(path, method: "POST", query: [])
        var components = URLComponents()
        components.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        return try await execute(request)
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

    private func execute<T: Decodable>(_ request: URLRequest) async throws -> T {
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
        do {
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decodingFailed
        }
    }
}
