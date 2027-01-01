import SwiftUI

/// Вкладка «Закладки» как в Anixart: списки просмотра, избранное, история и коллекции.
struct BookmarksView: View {
    enum Tab: Hashable {
        case list(BookmarkList)
        case favorites
        case history
        case collections
    }

    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var settings: SettingsStore
    @ObservedObject private var history = HistoryStore.shared

    @State private var tab: Tab = .list(.watching)
    @State private var releases: [Release] = []
    @State private var isLoading = false
    @State private var errorText: String?

    private let api = AnixartAPI()
    private let tabs: [Tab] = BookmarkList.allCases.map { .list($0) }
        + [.favorites, .history, .collections]

    var body: some View {
        ZStack {
            ThemeBackground()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ChipBar(items: tabs, selection: $tab, title: title)
                        .padding(.top, 4)

                    switch tab {
                    case .list, .favorites:
                        serverContent
                    case .history:
                        historyContent
                    case .collections:
                        CollectionsListView()
                    }
                }
                .padding(.bottom, 120)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Закладки")
        .navigationBarTitleDisplayMode(.large)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ProfileAvatarButton()
            }
        }
        .task(id: tab) { await load() }
        .refreshable { await load() }
    }

    private func title(_ tab: Tab) -> String {
        switch tab {
        case .list(let list): return list.title
        case .favorites: return "Избранное"
        case .history: return "История"
        case .collections: return "Коллекции"
        }
    }

    // MARK: - Списки и избранное (нужен вход)

    @ViewBuilder
    private var serverContent: some View {
        if session.token == nil {
            signInPrompt
        } else if let errorText {
            LoadStateView(message: errorText) { Task { await load() } }
        } else if isLoading && releases.isEmpty {
            ProgressView()
                .tint(settings.theme.accent)
                .frame(maxWidth: .infinity)
                .padding(.top, 50)
        } else if releases.isEmpty {
            EmptyStateView(
                icon: tab == .favorites ? "heart" : "bookmark",
                text: tab == .favorites ? "В избранном пока пусто." : "В списке «\(title(tab))» пока пусто."
            )
        } else {
            PosterGrid(releases: releases)
        }
    }

    private var signInPrompt: some View {
        VStack(spacing: 12) {
            Image(systemName: "person.crop.circle.badge.questionmark")
                .font(.system(size: 34))
                .foregroundStyle(.white.opacity(0.4))
            Text("Войдите в аккаунт, чтобы видеть свои списки и избранное.")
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

    // MARK: - История просмотра (локальная)

    @ViewBuilder
    private var historyContent: some View {
        if history.entries.isEmpty {
            EmptyStateView(icon: "clock", text: "История просмотра пуста.")
        } else {
            LazyVStack(spacing: 10) {
                ForEach(history.entries) { entry in
                    NavigationLink(value: Release.placeholder(id: entry.releaseID, title: entry.title, image: entry.poster)) {
                        HStack(spacing: 12) {
                            PosterImage(url: entry.posterURL, cornerRadius: 12)
                                .frame(width: 56, height: 82)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(entry.title)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                Text("\(entry.typeName) · \(entry.sourceName)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.white.opacity(0.6))
                                    .lineLimit(1)
                                Text("\(entry.position) серия" + progressText(entry))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(settings.theme.accent)
                            }
                            Spacer(minLength: 0)
                        }
                        .glassSurface(cornerRadius: CGFloat(settings.cardCorner))
                        .padding(.horizontal, 16)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func progressText(_ entry: HistoryEntry) -> String {
        guard entry.progress > 0 else { return "" }
        let minutes = Int(entry.progress) / 60
        let seconds = Int(entry.progress) % 60
        return String(format: " · %d:%02d", minutes, seconds)
    }

    // MARK: - Загрузка

    private func load() async {
        switch tab {
        case .history, .collections:
            return
        case .list(let list):
            guard session.token != nil else {
                releases = []
                errorText = nil
                return
            }
            if isLoading { return }
            isLoading = true
            errorText = nil
            do {
                releases = try await api.list(status: list.rawValue, page: 0)
            } catch {
                errorText = error.localizedDescription
            }
            isLoading = false
        case .favorites:
            guard session.token != nil else {
                releases = []
                errorText = nil
                return
            }
            if isLoading { return }
            isLoading = true
            errorText = nil
            do {
                releases = try await api.favorites(page: 0)
            } catch {
                errorText = error.localizedDescription
            }
            isLoading = false
        }
    }
}

extension Release {
    /// Минимальная карточка для перехода из истории к странице релиза.
    static func placeholder(id: Int, title: String, image: String?) -> Release {
        Release(
            id: id, titleRu: title, titleOriginal: nil, titleAlt: nil, image: image,
            year: nil, genres: nil, grade: nil, rating: nil, episodesTotal: nil,
            episodesReleased: nil, description: nil, status: nil, category: nil,
            source: nil, country: nil, studio: nil, director: nil, author: nil,
            duration: nil, releaseDate: nil, ageRating: nil, isFavorite: nil,
            isViewed: nil, profileListStatus: nil, lastViewEpisode: nil,
            lastViewTimestamp: nil, isAdult: nil, favoritesCount: nil, commentCount: nil
        )
    }
}
