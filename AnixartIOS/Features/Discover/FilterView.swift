import SwiftUI

/// Фильтр каталога: жанры и сортировка (POST filter/{page}).
struct FilterView: View {
    @EnvironmentObject private var settings: SettingsStore
    @State private var genres: [String] = []
    @State private var selectedGenres: Set<String> = []
    @State private var sort = 1
    @State private var releases: [Release] = []
    @State private var isLoading = false
    @State private var didRequest = false
    @State private var errorText: String?

    private let api = AnixartAPI()
    private let sorts: [(id: Int, title: String)] = [
        (1, "Популярное"), (3, "Рейтинг"), (4, "Новинки"), (5, "Обновления")
    ]

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            if !genres.isEmpty {
                genreChips
            }
            sortChips

            HStack(spacing: 10) {
                Button {
                    Task { await apply() }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "line.3.horizontal.decrease")
                        Text(isLoading ? "Ищем…" : "Показать")
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 11)
                    .background(
                        LinearGradient(colors: [settings.theme.accent, settings.theme.accent2],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
                .disabled(isLoading)

                if !selectedGenres.isEmpty {
                    Button {
                        selectedGenres = []
                    } label: {
                        Text("Сбросить жанры")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.7))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .glassCapsule(tint: nil, interactive: true)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)

            if let errorText {
                LoadStateView(message: errorText) { Task { await apply() } }
            } else if isLoading && releases.isEmpty {
                ProgressView()
                    .tint(settings.theme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
            } else if didRequest && releases.isEmpty {
                EmptyStateView(icon: "line.3.horizontal.decrease.circle", text: "По этим жанрам ничего не нашлось.")
            } else if !releases.isEmpty {
                PosterGrid(releases: releases)
            } else {
                Text("Выберите жанры и нажмите «Показать».")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
        }
        .task {
            if genres.isEmpty { await loadGenres() }
        }
    }

    private var genreChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(genres, id: \.self) { genre in
                    let isOn = selectedGenres.contains(genre)
                    Button {
                        if isOn { selectedGenres.remove(genre) } else { selectedGenres.insert(genre) }
                    } label: {
                        Text(genre)
                            .font(.system(size: 13, weight: isOn ? .semibold : .regular))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(
                                isOn
                                    ? AnyShapeStyle(LinearGradient(colors: [settings.theme.accent, settings.theme.accent2],
                                                                   startPoint: .topLeading, endPoint: .bottomTrailing))
                                    : AnyShapeStyle(Color.white.opacity(0.09)),
                                in: Capsule()
                            )
                            .overlay(Capsule().strokeBorder(Color.white.opacity(isOn ? 0.25 : 0.10), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .animation(settings.animation, value: isOn)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var sortChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(sorts, id: \.id) { item in
                    Button {
                        sort = item.id
                    } label: {
                        Text(item.title)
                            .font(.system(size: 13, weight: sort == item.id ? .semibold : .regular))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(
                                sort == item.id
                                    ? AnyShapeStyle(LinearGradient(colors: [settings.theme.accent, settings.theme.accent2],
                                                                   startPoint: .topLeading, endPoint: .bottomTrailing))
                                    : AnyShapeStyle(Color.white.opacity(0.09)),
                                in: Capsule()
                            )
                            .overlay(Capsule().strokeBorder(Color.white.opacity(sort == item.id ? 0.25 : 0.10), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .animation(settings.animation, value: sort)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    /// Жанры собираются из реального каталога: отдельной ручки списка жанров у сервера нет.
    private func loadGenres() async {
        do {
            let releases = try await api.catalog(page: 0, sort: 1)
            var seen: [String] = []
            for release in releases {
                for genre in release.genreList where !seen.contains(genre) {
                    seen.append(genre)
                }
            }
            genres = seen.sorted().prefix(40).map { $0 }
        } catch {
            genres = []
        }
    }

    private func apply() async {
        isLoading = true
        errorText = nil
        didRequest = true
        do {
            let parameters = AnixartAPI.FilterParameters(
                sort: sort,
                genres: selectedGenres.isEmpty ? nil : Array(selectedGenres),
                statusID: nil
            )
            releases = try await api.filtered(page: 0, parameters: parameters)
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }
}

/// Случайный релиз из каталога.
struct RandomReleaseView: View {
    @EnvironmentObject private var settings: SettingsStore
    @State private var release: Release?
    @State private var isLoading = false
    @State private var errorText: String?

    private let api = AnixartAPI()

    var body: some View {
        VStack(spacing: 14) {
            if let errorText {
                LoadStateView(message: errorText) { Task { await pick() } }
            } else if isLoading {
                ProgressView()
                    .tint(settings.theme.accent)
                    .padding(.top, 40)
            } else if let release {
                VStack(alignment: .leading, spacing: 10) {
                    PosterImage(url: release.posterURL, cornerRadius: CGFloat(settings.cardCorner) + 4)
                        .frame(width: 180, height: 270)
                        .frame(maxWidth: .infinity)
                    Text(release.title)
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                    if !release.genreList.isEmpty {
                        Text(release.genreList.joined(separator: " · "))
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.6))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                    }
                    NavigationLink(value: release) {
                        Text("Открыть релиз")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .glassSurface(cornerRadius: 16, interactive: true)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 24)
            }
            Button {
                Task { await pick() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "shuffle")
                    Text(release == nil ? "Выбрать случайный" : "Ещё случайный")
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .glassCapsule(tint: settings.theme.accent.opacity(0.35), interactive: true)
            }
            .buttonStyle(.plain)
            .disabled(isLoading)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 10)
    }

    private func pick() async {
        isLoading = true
        errorText = nil
        do {
            let sortOptions = [1, 3, 4, 5]
            let page = Int.random(in: 0...4)
            let items = try await api.catalog(page: page, sort: sortOptions.randomElement() ?? 1)
            release = items.randomElement()
            if release == nil { errorText = "Не удалось выбрать релиз." }
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }
}
