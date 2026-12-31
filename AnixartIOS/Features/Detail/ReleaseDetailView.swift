import SwiftUI

struct PlayerRoute: Identifiable {
    let id = UUID()
    let release: Release
    let type: ReleaseType
    let source: ReleaseSource
    let episodes: [ReleaseEpisode]
    let startPosition: Int
}

struct ReleaseDetailView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var settings: SettingsStore

    @State private var release: Release
    @State private var types: [ReleaseType] = []
    @State private var selectedType: ReleaseType?
    @State private var sources: [ReleaseSource] = []
    @State private var selectedSource: ReleaseSource?
    @State private var episodes: [ReleaseEpisode] = []
    @State private var isLoadingTypes = true
    @State private var isLoadingEpisodes = false
    @State private var errorText: String?
    @State private var episodesError: String?
    @State private var isFavorite: Bool
    @State private var favoriteBusy = false
    @State private var favoriteError: String?
    @State private var descriptionExpanded = false
    @State private var playerRoute: PlayerRoute?

    private let api = AnixartAPI()
    private let history = HistoryStore.shared

    init(initial: Release) {
        _release = State(initialValue: initial)
        _isFavorite = State(initialValue: initial.isFavorite ?? false)
    }

    var body: some View {
        ZStack {
            ThemeBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    actionRow
                    if !release.genreList.isEmpty { genreRow }
                    descriptionBlock
                    factsBlock
                    episodeSection
                }
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle(release.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task { await loadDetails() }
        .fullScreenCover(item: $playerRoute) { route in
            PlayerView(route: route)
        }
    }

    // MARK: - Заголовок

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            PosterImage(url: release.posterURL, cornerRadius: CGFloat(settings.cardCorner))
                .frame(width: 120, height: 180)
            VStack(alignment: .leading, spacing: 6) {
                Text(release.title)
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                if let original = release.originalTitle {
                    Text(original)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(2)
                }
                if let rating = release.ratingText {
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(hex: 0xFFC857))
                        Text(rating)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                        if let count = release.rating, count > 0 {
                            Text("(\(count))")
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.45))
                        }
                    }
                }
                if let status = release.status?.name {
                    Text(status)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(settings.theme.accent)
                }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var actionRow: some View {
        HStack(spacing: 10) {
            Button {
                startWatching()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                    Text(buttonTitle)
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(
                    LinearGradient(colors: [settings.theme.accent, settings.theme.accent2],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.25), lineWidth: 1)
                )
                .shadow(color: settings.theme.accent.opacity(0.35), radius: 12, y: 6)
            }
            .buttonStyle(.plain)
            .disabled(selectedSource == nil || episodes.isEmpty)
            .opacity((selectedSource == nil || episodes.isEmpty) ? 0.5 : 1)

            Button {
                Task { await toggleFavorite() }
            } label: {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(isFavorite ? settings.theme.accent : .white)
                    .frame(width: 48, height: 46)
                    .glassSurface(cornerRadius: 16, interactive: true)
            }
            .buttonStyle(.plain)
            .disabled(favoriteBusy)
        }
        .padding(.horizontal, 16)
    }

    private var buttonTitle: String {
        if let entry = history.latest(for: release.id) {
            return "Продолжить с \(entry.position) серии"
        }
        return "Смотреть"
    }

    private var genreRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(release.genreList, id: \.self) { genre in
                    Text(genre)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .glassCapsule(tint: nil, interactive: false)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var descriptionBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            let text = release.description ?? ""
            if !text.isEmpty {
                Text(text)
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.88))
                    .lineLimit(descriptionExpanded ? nil : 5)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
                Button(descriptionExpanded ? "Свернуть" : "Читать далее") {
                    withAnimation(.smooth(duration: 0.3)) { descriptionExpanded.toggle() }
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(settings.theme.accent)
                .padding(.horizontal, 16)
            }
        }
    }

    private var factsBlock: some View {
        let rows: [(String, String?)] = [
            ("Тип", release.category?.name),
            ("Год", release.year),
            ("Серии", release.episodesTotal.map { "\($0)" }),
            ("Длительность", release.duration.map { "\($0) мин." }),
            ("Статус", release.status?.name),
            ("Страна", release.country),
            ("Студия", release.studio),
            ("Режиссёр", release.director),
            ("Автор", release.author),
            ("Выход", release.releaseDate),
            ("Возраст", release.ageText)
        ].filter { $0.1 != nil && !($0.1 ?? "").isEmpty }

        return GlassCard(cornerRadius: CGFloat(settings.cardCorner)) {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .top, spacing: 12) {
                        Text(row.0)
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.5))
                            .frame(width: 100, alignment: .leading)
                        Text(row.1 ?? "")
                            .font(.system(size: 13))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 7)
                    if row.0 != rows.last?.0 {
                        Divider().overlay(Color.white.opacity(0.08))
                    }
                }
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Серии

    private var episodeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Озвучка и субтитры")
                .padding(.horizontal, -16)
            if isLoadingTypes && types.isEmpty {
                ProgressView().tint(settings.theme.accent).padding(.horizontal, 16)
            } else if types.isEmpty {
                Text(errorText ?? "Для этого релиза нет доступных озвучек.")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.horizontal, 16)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(types) { type in
                            chip(type.name, selected: selectedType?.id == type.id) {
                                Task { await selectType(type) }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }

                if !sources.isEmpty {
                    SectionTitle(text: "Источник")
                        .padding(.horizontal, -16)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(sources) { source in
                                chip(source.name, selected: selectedSource?.id == source.id) {
                                    Task { await selectSource(source) }
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }

                SectionTitle(text: "Серии")
                    .padding(.horizontal, -16)

                if let episodesError {
                    LoadStateView(message: episodesError) { Task { await reloadEpisodes() } }
                } else if isLoadingEpisodes {
                    ProgressView().tint(settings.theme.accent).padding(.horizontal, 16)
                } else if episodes.isEmpty {
                    Text("Список серий пуст.")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.65))
                        .padding(.horizontal, 16)
                } else {
                    episodeGrid
                }
            }
            if let favoriteError {
                Text(favoriteError)
                    .font(.system(size: 12))
                    .foregroundStyle(settings.theme.accent)
                    .padding(.horizontal, 16)
            }
        }
        .padding(.horizontal, 16)
    }

    private var episodeGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 5)
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(episodes) { episode in
                let watched = episode.isWatched ?? false
                let progress = history.progress(
                    releaseID: release.id, typeID: selectedType?.id ?? 0,
                    sourceID: selectedSource?.id ?? 0, position: episode.position
                )
                Button {
                    openPlayer(position: episode.position)
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(watched ? settings.theme.accent.opacity(0.28) : Color.white.opacity(0.08))
                        Text("\(episode.position)")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(watched ? settings.theme.accent : .white)
                        if let progress, progress > 0, !watched {
                            VStack {
                                Spacer()
                                GeometryReader { geo in
                                    Rectangle()
                                        .fill(settings.theme.accent)
                                        .frame(width: geo.size.width * CGFloat(min(max(progress, 0), 1)), height: 3)
                                }
                                .frame(height: 3)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                    .frame(height: 42)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func chip(_ text: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                .foregroundStyle(.white)
                .padding(.horizontal, 13)
                .padding(.vertical, 9)
                .background(
                    selected
                        ? AnyShapeStyle(LinearGradient(colors: [settings.theme.accent, settings.theme.accent2],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing))
                        : AnyShapeStyle(Color.white.opacity(0.09)),
                    in: Capsule()
                )
                .overlay(Capsule().strokeBorder(Color.white.opacity(selected ? 0.25 : 0.10), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .animation(settings.animation, value: selected)
    }

    // MARK: - Загрузка

    private func loadDetails() async {
        isLoadingTypes = true
        errorText = nil
        do {
            async let fullRelease = api.release(id: release.id)
            async let loadedTypes = api.types(releaseID: release.id)
            release = try await fullRelease
            isFavorite = release.isFavorite ?? isFavorite
            types = try await loadedTypes
            if let first = types.first {
                await selectType(first)
            }
        } catch {
            errorText = error.localizedDescription
        }
        isLoadingTypes = false
    }

    private func selectType(_ type: ReleaseType) async {
        selectedType = type
        selectedSource = nil
        episodes = []
        episodesError = nil
        isLoadingEpisodes = true
        do {
            let loaded = try await api.sources(releaseID: release.id, typeID: type.id)
            guard selectedType?.id == type.id else { return }
            sources = loaded
            if let first = loaded.first {
                await selectSource(first)
            } else {
                episodesError = "Для этой озвучки нет источников."
            }
        } catch {
            guard selectedType?.id == type.id else { return }
            episodesError = error.localizedDescription
        }
        isLoadingEpisodes = false
    }

    private func selectSource(_ source: ReleaseSource) async {
        selectedSource = source
        episodes = []
        episodesError = nil
        await reloadEpisodes()
    }

    private func reloadEpisodes() async {
        guard let type = selectedType, let source = selectedSource else { return }
        isLoadingEpisodes = true
        episodesError = nil
        do {
            let loaded = try await api.episodes(releaseID: release.id, typeID: type.id, sourceID: source.id)
            if selectedType?.id == type.id, selectedSource?.id == source.id {
                episodes = loaded.sorted { $0.position < $1.position }
            }
        } catch {
            if selectedType?.id == type.id, selectedSource?.id == source.id {
                episodesError = error.localizedDescription
            }
        }
        isLoadingEpisodes = false
    }

    private func toggleFavorite() async {
        guard !favoriteBusy else { return }
        favoriteBusy = true
        favoriteError = nil
        let next = !isFavorite
        if session.token == nil {
            favoriteError = "Войдите в аккаунт, чтобы сохранять в избранное."
            favoriteBusy = false
            return
        }
        do {
            if next {
                try await api.addFavorite(releaseID: release.id)
            } else {
                try await api.removeFavorite(releaseID: release.id)
            }
            isFavorite = next
        } catch {
            favoriteError = error.localizedDescription
        }
        favoriteBusy = false
    }

    private func startWatching() {
        guard let type = selectedType, let source = selectedSource, !episodes.isEmpty else { return }
        let latest = history.latest(for: release.id)
        let position: Int
        if let latest, episodes.contains(where: { $0.position == latest.position }) {
            position = latest.position
        } else {
            position = episodes[0].position
        }
        openPlayer(position: position)
    }

    private func openPlayer(position: Int) {
        guard let type = selectedType, let source = selectedSource else { return }
        playerRoute = PlayerRoute(
            release: release, type: type, source: source,
            episodes: episodes, startPosition: position
        )
    }
}
