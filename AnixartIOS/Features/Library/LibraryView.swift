import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var settings: SettingsStore
    @ObservedObject private var history = HistoryStore.shared

    @State private var segment = 0
    @State private var favorites: [Release] = []
    @State private var isLoadingFavorites = false
    @State private var favoritesError: String?

    private let api = AnixartAPI()

    var body: some View {
        ZStack {
            ThemeBackground()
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
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Библиотека")
        .navigationBarTitleDisplayMode(.large)
        .toolbarBackground(.hidden, for: .navigationBar)
        .navigationDestination(for: Release.self) { ReleaseDetailView(initial: $0) }
        .task { if segment == 0 { await loadFavorites() } }
        .onChange(of: segment) { _, _ in
            if segment == 0 { Task { await loadFavorites() } }
        }
    }

    @ViewBuilder
    private var favoritesContent: some View {
        if session.token == nil {
            emptyMessage("Войдите в аккаунт во вкладке «Профиль», чтобы видеть серверное избранное.", icon: "heart")
        } else if let favoritesError {
            LoadStateView(message: favoritesError) { Task { await loadFavorites() } }
        } else if isLoadingFavorites && favorites.isEmpty {
            ProgressView().tint(settings.theme.accent).padding(.top, 60).frame(maxWidth: .infinity)
        } else if favorites.isEmpty {
            emptyMessage("В избранном пока пусто.", icon: "heart")
        } else {
            PosterGrid(releases: favorites)
        }
    }

    @ViewBuilder
    private var historyContent: some View {
        if history.entries.isEmpty {
            emptyMessage("История просмотра пуста.", icon: "clock")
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

    private func emptyMessage(_ text: String, icon: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 32))
                .foregroundStyle(.white.opacity(0.35))
            Text(text)
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.65))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
        .padding(.horizontal, 24)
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
