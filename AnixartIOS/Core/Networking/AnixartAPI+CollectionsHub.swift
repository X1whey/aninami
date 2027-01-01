import Foundation

/// Коллекции недели: GET collection/hub, поле weekly.
/// В discover/hub поле collections — обычные пользовательские коллекции,
/// а отобранные недельные лежат только здесь.
struct CollectionHub: Decodable {
    let code: Int?
    let weekly: [AniCollection]?
    let recommended: [AniCollection]?
    let my: [AniCollection]?
    let myCount: Int?
}

extension AnixartAPI {
    func collectionHub() async throws -> CollectionHub {
        let response: CollectionHub = try await client.get("collection/hub", token: TokenStore.read())
        if let code = response.code, code != 0 { throw APIError.apiCode(code) }
        return response
    }

    /// Только коллекции недели.
    func weeklyCollections() async throws -> [AniCollection] {
        let hub = try await collectionHub()
        return hub.weekly ?? []
    }
}
