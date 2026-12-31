import SwiftUI

/// Вкладка «Лента» как в Anixart: статьи каналов и блогов, на которые подписан.
struct FeedView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var settings: SettingsStore
    @State private var articles: [FeedArticle] = []
    @State private var page = 0
    @State private var isLoading = false
    @State private var hasMore = true
    @State private var errorText: String?

    private let api = AnixartAPI()

    var body: some View {
        ZStack {
            ThemeBackground()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if session.token == nil {
                        signInPrompt
                    } else if let errorText, articles.isEmpty {
                        LoadStateView(message: errorText) { Task { await reload() } }
                    } else if isLoading && articles.isEmpty {
                        ProgressView()
                            .tint(settings.theme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 50)
                    } else if articles.isEmpty {
                        EmptyStateView(icon: "newspaper", text: "В ленте пока пусто. Подпишитесь на каналы и блоги.")
                    } else {
                        ForEach(articles) { article in
                            ArticleCard(article: article)
                                .onAppear {
                                    if article.id == articles.last?.id, hasMore, !isLoading {
                                        Task { await loadNextPage() }
                                    }
                                }
                        }
                        if isLoading {
                            ProgressView().tint(settings.theme.accent).padding(.vertical, 12).frame(maxWidth: .infinity)
                        } else if hasMore {
                            Button("Показать ещё") { Task { await loadNextPage() } }
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 11)
                                .glassCapsule(interactive: true)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 4)
                        }
                    }
                }
                .padding(.bottom, 120)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Лента")
        .navigationBarTitleDisplayMode(.large)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ProfileAvatarButton()
            }
        }
        .task { if session.token != nil, articles.isEmpty { await reload() } }
    }

    private var signInPrompt: some View {
        VStack(spacing: 12) {
            Image(systemName: "newspaper")
                .font(.system(size: 34))
                .foregroundStyle(.white.opacity(0.4))
            Text("Лента показывает записи каналов и блогов, на которые вы подписаны. Войдите в аккаунт, чтобы её видеть.")
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.65))
                .multilineTextAlignment(.center)
            NavigationLink {
                ProfileView()
            } label: {
                Text("Открыть профиль")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 11)
                    .glassCapsule(tint: settings.theme.accent.opacity(0.35), interactive: true)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 50)
        .padding(.horizontal, 24)
    }

    private func reload() async {
        page = 0
        hasMore = true
        errorText = nil
        articles = []
        await loadNextPage()
    }

    private func loadNextPage() async {
        guard !isLoading else { return }
        isLoading = true
        errorText = nil
        do {
            let items = try await api.feed(page: page)
            let known = Set(articles.map(\.id))
            articles.append(contentsOf: items.filter { !known.contains($0.id) })
            hasMore = !items.isEmpty
            page += 1
        } catch {
            errorText = error.localizedDescription
            hasMore = false
        }
        isLoading = false
    }
}

/// Карточка статьи в ленте.
struct ArticleCard: View {
    let article: FeedArticle
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(settings.theme.accent.opacity(0.9))
                VStack(alignment: .leading, spacing: 1) {
                    Text(article.author)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    if let channel = article.channel {
                        Text(channel)
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }
                Spacer(minLength: 0)
                if let dateText = article.dateText {
                    Text(dateText)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            if let url = article.imageURL {
                PosterImage(url: url, cornerRadius: 14)
                    .frame(height: 180)
            }
            Text(article.title)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(3)
            if !article.text.isEmpty {
                Text(article.text)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(4)
            }
            if article.comments > 0 {
                Label("\(article.comments)", systemImage: "bubble.right")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: CGFloat(settings.cardCorner) + 4)
        .padding(.horizontal, 16)
    }
}
