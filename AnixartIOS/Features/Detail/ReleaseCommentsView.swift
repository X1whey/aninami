import SwiftUI

/// Комментарии к релизу как в Anixart: список с аватарами, лайками и ответами,
/// внизу поле для своего комментария. API: release/comment/all/{id}/{page}, release/comment/add/{id}.
struct ReleaseCommentsView: View {
    let releaseID: Int
    let releaseTitle: String

    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var settings: SettingsStore
    @State private var comments: [ReleaseCommentItem] = []
    @State private var totalCount = 0
    @State private var page = 0
    @State private var totalPages = 1
    @State private var isLoading = true
    @State private var errorText: String?
    @State private var draft = ""
    @State private var sending = false
    @State private var sendError: String?

    private let api = AnixartAPI()

    var body: some View {
        ZStack {
            ThemeBackground()
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if isLoading && comments.isEmpty {
                            ProgressView()
                                .tint(settings.theme.accent)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 40)
                        } else if let errorText, comments.isEmpty {
                            LoadStateView(message: errorText) { Task { await reload() } }
                        } else if comments.isEmpty {
                            EmptyStateView(icon: "bubble.left.and.bubble.right", text: "Комментариев пока нет.")
                        } else {
                            if totalCount > 0 {
                                Text("\(totalCount) \(commentsWord(totalCount))")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.white.opacity(0.5))
                                    .padding(.horizontal, 16)
                                    .padding(.top, 8)
                                    .padding(.bottom, 4)
                            }
                            ForEach(comments) { comment in
                                CommentRow(comment: comment)
                                Divider().overlay(Color.white.opacity(0.08)).padding(.horizontal, 16)
                            }
                            if page + 1 < totalPages {
                                Button {
                                    Task { await loadMore() }
                                } label: {
                                    Group {
                                        if isLoading {
                                            ProgressView().tint(settings.theme.accent)
                                        } else {
                                            Text("Показать ещё")
                                                .font(.system(size: 14, weight: .semibold))
                                                .foregroundStyle(settings.theme.accent)
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 16)
                                }
                                .buttonStyle(.plain)
                                .disabled(isLoading)
                            }
                            if let errorText {
                                Text(errorText)
                                    .font(.system(size: 12))
                                    .foregroundStyle(settings.theme.accent)
                                    .padding(.horizontal, 16)
                            }
                        }
                    }
                    .padding(.bottom, 12)
                }
                .scrollIndicators(.hidden)
                .refreshable { await reload() }

                composer
            }
        }
        .navigationTitle("Комментарии")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task { if comments.isEmpty { await reload() } }
    }

    private var composer: some View {
        VStack(spacing: 6) {
            if let sendError {
                Text(sendError)
                    .font(.system(size: 12))
                    .foregroundStyle(settings.theme.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if session.token == nil {
                Text("Войдите в аккаунт, чтобы написать комментарий.")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 10) {
                    TextField("", text: $draft, prompt: Text("Написать комментарий…").foregroundStyle(.white.opacity(0.45)), axis: .vertical)
                        .font(.system(size: 14))
                        .foregroundStyle(.white)
                        .lineLimit(1...4)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    Button {
                        Task { await send() }
                    } label: {
                        Group {
                            if sending {
                                ProgressView().tint(settings.theme.accent)
                            } else {
                                Image(systemName: "arrow.up")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(width: 38, height: 38)
                        .background(settings.theme.accent, in: Circle())
                        .opacity(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sending ? 0.4 : 1)
                    }
                    .buttonStyle(.plain)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sending)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(Color(hex: 0x0E0E11).opacity(0.92))
    }

    private func commentsWord(_ count: Int) -> String {
        let mod10 = count % 10, mod100 = count % 100
        if mod10 == 1 && mod100 != 11 { return "комментарий" }
        if (2...4).contains(mod10) && !(12...14).contains(mod100) { return "комментария" }
        return "комментариев"
    }

    private func reload() async {
        isLoading = true
        errorText = nil
        do {
            let first = try await api.comments(releaseID: releaseID, page: 0)
            comments = first.content
            totalCount = first.totalCount
            totalPages = max(1, first.totalPageCount)
            page = 0
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }

    private func loadMore() async {
        guard !isLoading, page + 1 < totalPages else { return }
        isLoading = true
        errorText = nil
        do {
            let next = try await api.comments(releaseID: releaseID, page: page + 1)
            let known = Set(comments.map(\.id))
            comments.append(contentsOf: next.content.filter { !known.contains($0.id) })
            totalCount = next.totalCount
            totalPages = max(1, next.totalPageCount)
            page += 1
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending else { return }
        sending = true
        sendError = nil
        do {
            let added = try await api.addComment(releaseID: releaseID, message: text)
            if let added {
                comments.insert(added, at: 0)
                totalCount += 1
            } else {
                await reload()
            }
            draft = ""
        } catch {
            sendError = error.localizedDescription
        }
        sending = false
    }
}

// MARK: - Строка комментария

private struct CommentRow: View {
    let comment: ReleaseCommentItem
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var settings: SettingsStore
    @State private var liked = false
    @State private var voteCount = 0
    @State private var voting = false
    @State private var hint: String?

    private let api = AnixartAPI()

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Avatar(url: comment.profile?.avatarProxiedURL, size: 36)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(comment.authorName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let date = comment.date {
                        Text(date.formatted(.relative(presentation: .named)))
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.45))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                Text(comment.isDeleted == true ? "Комментарий удалён" : (comment.message ?? ""))
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(comment.isDeleted == true ? 0.45 : 0.88))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 14) {
                    Button {
                        Task { await toggleLike() }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: liked ? "hand.thumbsup.fill" : "hand.thumbsup")
                                .font(.system(size: 12, weight: .semibold))
                            Text("\(voteCount)")
                                .font(.system(size: 12, weight: .semibold))
                                .contentTransition(.numericText())
                        }
                        .foregroundStyle(liked ? settings.theme.accent : .white.opacity(0.5))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            liked ? settings.theme.accent.opacity(0.16) : Color.white.opacity(0.06),
                            in: Capsule()
                        )
                        .scaleEffect(voting ? 0.92 : 1)
                        .animation(.smooth(duration: 0.2), value: voting)
                        .animation(.smooth(duration: 0.2), value: liked)
                    }
                    .buttonStyle(.plain)
                    .disabled(voting || comment.canLike == false)
                    if let replies = comment.replyCount, replies > 0 {
                        Label("\(replies)", systemImage: "bubble.left")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    if comment.isSpoiler == true {
                        Text("Спойлер")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(settings.theme.accent)
                    }
                }
                .padding(.top, 2)
                if let hint {
                    Text(hint)
                        .font(.system(size: 12))
                        .foregroundStyle(settings.theme.accent)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .onAppear {
            if !voting {
                liked = (comment.vote ?? 0) == CommentVote.like
                voteCount = comment.voteCount ?? 0
            }
        }
    }

    private func toggleLike() async {
        guard !voting else { return }
        hint = nil
        guard session.token != nil else {
            hint = "Войдите в аккаунт, чтобы ставить лайки."
            return
        }
        // Сервер Anixart не принимает снятие лайка (vote 0 -> code 1),
        // поэтому повторный тап по лайкнутому только объясняет это.
        if liked {
            hint = "Снять лайк нельзя: сервер не принимает."
            return
        }
        voting = true
        let previousCount = voteCount
        withAnimation(.smooth(duration: 0.2)) {
            liked = true
            voteCount = previousCount + 1
        }
        do {
            try await api.voteComment(commentID: comment.id, vote: CommentVote.like)
        } catch {
            withAnimation(.smooth(duration: 0.2)) {
                liked = false
                voteCount = previousCount
            }
            hint = CommentVote.message(for: error)
        }
        voting = false
    }
}

/// Круглый аватар с заглушкой при отсутствии картинки.
struct Avatar: View {
    let url: URL?
    let size: CGFloat

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url, transaction: Transaction(animation: .easeIn(duration: 0.2))) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    private var placeholder: some View {
        Image(systemName: "person.fill")
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(0.14))
    }
}
