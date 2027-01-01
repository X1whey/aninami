import Foundation

/// Значения голоса за комментарий в Anixart (из APK: Vote.VOTE_MINUS=1, VOTE_NONE=0, VOTE_PLUS=2).
/// Лайк — это 2, а не 1: единица означает дизлайк.
enum CommentVote {
    static let none = 0
    static let dislike = 1
    static let like = 2

    /// Человеческий текст ошибки голосования.
    /// На проверке живого аккаунта сервер принимает лайк (2) и дизлайк (1).
    /// Голос снимается повторной отправкой того же голоса: сервер переключает
    /// его сам (vote 2 при стоящем лайке -> vote 0, счётчик -1).
    /// Vote 0 (VOTE_NONE) сервер не принимает: отвечает кодом 1.
    static func message(for error: Error) -> String {
        if case APIError.apiCode(let code) = error {
            switch code {
            case 1: return "Комментарий не найден или удалён."
            case 2: return "Превышен дневной лимит на отрицательные оценки."
            case 3: return "Аккаунт слишком новый: лайки пока недоступны."
            case 401: return "Сессия истекла. Войдите заново."
            default: return "Сервер вернул код \(code)."
            }
        }
        return error.localizedDescription
    }
}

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

    /// Релиз комментария (release/comment/{id}). Нужен для карточек обзора:
    /// в discover/hub у части комментариев release приходит числом, без названия и постера.
    func commentRelease(commentID: Int) async throws -> Release? {
        struct Envelope: Decodable {
            let code: Int?
            let release: Release?
        }
        let response: Envelope = try await client.get(
            "release/comment/\(commentID)", token: TokenStore.read()
        )
        if let code = response.code, code != 0 { throw APIError.apiCode(code) }
        return response.release
    }

    /// Голос за комментарий: 2 — лайк, 1 — дизлайк. Повторный тот же голос снимает его.
    func voteComment(commentID: Int, vote: Int) async throws {
        let response: CommentVoteEnvelope = try await client.get(
            "release/comment/vote/\(commentID)/\(vote)", token: TokenStore.read()
        )
        if let code = response.code, code != 0 { throw APIError.apiCode(code) }
    }
}
