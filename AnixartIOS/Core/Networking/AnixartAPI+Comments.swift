import Foundation

/// Комментарий к релизу (release/comment/all/{id}/{page}, как в Anixart 11.3).
struct ReleaseCommentItem: Decodable, Identifiable, Hashable {
    let id: Int
    let profile: Profile?
    let message: String?
    let timestamp: Int?
    let vote: Int?
    let voteCount: Int?
    let replyCount: Int?
    let isSpoiler: Bool?
    let isDeleted: Bool?
    let canLike: Bool?

    var date: Date? {
        guard let timestamp, timestamp > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(timestamp))
    }

    var authorName: String {
        profile?.displayName ?? "Аноним"
    }
}

struct CommentPage {
    let content: [ReleaseCommentItem]
    let totalCount: Int
    let totalPageCount: Int
}

private struct CommentPageEnvelope: Decodable {
    let code: Int?
    let content: [ReleaseCommentItem]?
    let totalCount: Int?
    let totalPageCount: Int?
}

private struct CommentAddedEnvelope: Decodable {
    let code: Int?
    let comment: ReleaseCommentItem?
}

private struct CommentVoteEnvelope: Decodable {
    let code: Int?
}

/// Ручки комментариев к релизу (ReleaseCommentApi).
extension AnixartAPI {
    func comments(releaseID: Int, page: Int) async throws -> CommentPage {
        let response: CommentPageEnvelope = try await client.get(
            "release/comment/all/\(releaseID)/\(max(0, page))", token: TokenStore.read()
        )
        if let code = response.code, code != 0 { throw APIError.apiCode(code) }
        return CommentPage(
            content: response.content ?? [],
            totalCount: response.totalCount ?? 0,
            totalPageCount: response.totalPageCount ?? 1
        )
    }

    /// Отправка комментария. Коды ошибок Anixart: 6 — бан, 7 — пустой текст, 8 — слишком длинный и т.п.
    @discardableResult
    func addComment(releaseID: Int, message: String, spoiler: Bool = false) async throws -> ReleaseCommentItem? {
        struct Body: Encodable {
            let message: String
            let spoiler: Bool
        }
        let response: CommentAddedEnvelope = try await client.postJSON(
            "release/comment/add/\(releaseID)",
            body: Body(message: message, spoiler: spoiler),
            token: TokenStore.read()
        )
        if let code = response.code, code != 0 { throw APIError.apiCode(code) }
        return response.comment
    }

    /// Голос за комментарий: 1 — лайк, -1 — дизлайк, 0 — снять голос.
    func voteComment(commentID: Int, vote: Int) async throws {
        let response: CommentVoteEnvelope = try await client.get(
            "release/comment/vote/\(commentID)/\(vote)", token: TokenStore.read()
        )
        if let code = response.code, code != 0 { throw APIError.apiCode(code) }
    }
}
