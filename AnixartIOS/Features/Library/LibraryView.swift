import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var session: SessionStore
    @ObservedObject private var history = HistoryStore.shared

    @State private var segment = 0
    @State private var favorites: [Release] = []
    @State private var isLoadingFavorites = false
    @State private var favoritesError: String?

    private let api = AnixartAPI()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Раздел", selection: $segment) {
                    Text("Коллекция").tag(0)
                    Text("История").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 4)

                if segment == 0 {
                    favoritesContent
                } else {
                    historyContent
                }
            }
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Библиотека")
        .navigationBarTitleDisplayMode(.large)
        .navigationDestination(for: Release.self) { ReleaseDetailView(initial: $0) }
        .task { if segment == 0 { await loadFavorites() } }
        .onChange(of: segment) { _, _ in
            if segment == 0 { Task { await loadFavorites() } }
        }
    }

    @ViewBuilder
    private var favoritesContent: some View {
        if session.token == nil {
            Text("Войдите в аккаунт во вкладке «Профиль», чтобы видеть серверное избранное.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 60)
                .padding(.horizontal, 24)
        } else if let favoritesError {
            LoadStateView(message: favoritesError) { Task { await loadFavorites() } }
        } else if isLoadingFavorites && favorites.isEmpty {
            ProgressView().tint(Theme.accent).padding(.top, 60).frame(maxWidth: .infinity)
        } else if favorites.isEmpty {
            Text("В избранном пока пусто.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.top, 60)
        } else {
            PosterGrid(releases: favorites)
        }
    }

    @ViewBuilder
    private var historyContent: some View {
        if history.entries.isEmpty {
            Text("История просмотра пуста.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.top, 60)
        } else {
            LazyVStack(spacing: 0) {
                ForEach(history.entries) { entry in
                    NavigationLink(value: entry.asRelease) {
                        HStack(spacing: 12) {
                            PosterImage(url: entry.posterURL, cornerRadius: 8)
                                .frame(width: 54, height: 80)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(entry.title)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Theme.text)
                                    .lineLimit(2)
                                Text("\(entry.typeName) · \(entry.sourceName)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(1)
                                Text("\(entry.position) серия" + progressText(entry))
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.accent)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(Theme.separator).padding(.leading, 82)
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

    private func loadFavorites() async {
        guard session.token != nil else { return }
        isLoadingFavorites = true
        favoritesError = nil
        do {
            favorites = try await api.favorites(page: 0)
        } catch {
            favoritesError = error.localizedDescription
        }
        isLoadingFavorites = false
    }
}

private extension HistoryEntry {
    var asRelease: Release {
        Release.placeholder(id: releaseID, title: title, image: poster)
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
            lastViewTimestamp: nil, isAdult: nil
        )
    }
}
