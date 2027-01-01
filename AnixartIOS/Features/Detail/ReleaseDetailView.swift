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
    @State private var listStatus: Int?
    @State private var listBusy = false
    @State private var showComments = false
    @State private var descriptionExpanded = false
    @State private var playerRoute: PlayerRoute?
    @State private var watchedOverride: [Int: Bool] = [:]
    @State private var watchBusy = false

    private let api = AnixartAPI()
    private let history = HistoryStore.shared

    init(initial: Release) {
        _release = State(initialValue: initial)
        _isFavorite = State(initialValue: initial.isFavorite ?? false)
        _listStatus = State(initialValue: initial.profileListStatus)
    }

    var body: some View {
        ZStack {
            ThemeBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ReleaseHero(
                        release: release,
                        listStatus: listStatus,
                        isFavorite: isFavorite,
                        listBusy: listBusy,
                        favoriteBusy: favoriteBusy,
                        playTitle: buttonTitle,
                        playEnabled: selectedSource != nil && !episodes.isEmpty,
                        onSelectList: { list in Task { await selectList(list) } },
                        onToggleFavorite: { Task { await toggleFavorite() } },
                        onComments: { showComments = true },
                        onPlay: { startWatching() }
                    )
                    if let favoriteError {
                        Text(favoriteError)
                            .font(.system(size: 12))
                            .foregroundStyle(settings.theme.accent)
                            .padding(.horizontal, 16)
                    }
                    if !release.genreList.isEmpty { genreRow }
                    descriptionBlock
                    factsBlock
                    episodeSection
                }
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task { await loadDetails() }
        .navigationDestination(isPresented: $showComments) {
            ReleaseCommentsView(releaseID: release.id, releaseTitle: release.title)
        }
        .fullScreenCover(item: $playerRoute, onDismiss: {
            watchedOverride = [:]
            Task { await reloadEpisodes() }
        }) { route in
            PlayerView(route: route)
        }
    }

    private var buttonTitle: String {
        if let entry = history.latest(for: release.id) {
            return "Продолжить с \(entry.position) серии"
        }
        return "Воспроизвести"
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
        }
        .padding(.horizontal, 16)
    }

    private var episodeGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 5)
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(episodes) { episode in
                let watched = watchedOverride[episode.position] ?? (episode.isWatched ?? false)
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
                .contextMenu {
                    Button {
                        Task { await toggleWatched(episode, watched: watched) }
                    } label: {
                        Label(watched ? "Снять отметку просмотра" : "Отметить просмотренной",
                              systemImage: watched ? "eye.slash" : "checkmark.circle")
                    }
                }
            }
        }
    }

    private func toggleWatched(_ episode: ReleaseEpisode, watched: Bool) async {
        if selectedSource?.id == AnimelibAPI.sourceID {
            watchedOverride[episode.position] = !watched
            return
        }
        guard !watchBusy, let source = selectedSource else { return }
        watchBusy = true
        do {
            if watched {
                try await api.markUnwatched(releaseID: release.id, sourceID: source.id, position: episode.position)
            } else {
                try await api.markWatched(releaseID: release.id, sourceID: source.id, position: episode.position)
            }
            watchedOverride[episode.position] = !watched
        } catch {
            favoriteError = error.localizedDescription
        }
        watchBusy = false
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
            listStatus = release.profileListStatus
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
            var loaded = try await api.sources(releaseID: release.id, typeID: type.id)
            if AnimelibTokenStore.token != nil {
                loaded.append(ReleaseSource(
                    id: AnimelibAPI.sourceID,
                    name: AnimelibAPI.sourceName,
                    episodesCount: nil,
                    quality: 2160,
                    isViewed: nil,
                    pinned: nil
                ))
            }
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
            let loaded: [ReleaseEpisode]
            if source.id == AnimelibAPI.sourceID {
                loaded = try await AnimelibAPI.episodes(title: release.title, originalTitle: release.originalTitle)
            } else {
                loaded = try await api.episodes(releaseID: release.id, typeID: type.id, sourceID: source.id)
            }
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

    // MARK: - Список и избранное

    private func selectList(_ list: BookmarkList?) async {
        guard !listBusy else { return }
        favoriteError = nil
        guard session.token != nil else {
            favoriteError = "Войдите в аккаунт, чтобы сохранять в списки."
            return
        }
        listBusy = true
        do {
            if let list {
                if listStatus == list.rawValue {
                    try await api.removeFromList(status: list.rawValue, releaseID: release.id)
                    listStatus = nil
                } else {
                    try await api.addToList(status: list.rawValue, releaseID: release.id)
                    listStatus = list.rawValue
                }
            } else if let current = listStatus {
                try await api.removeFromList(status: current, releaseID: release.id)
                listStatus = nil
            }
        } catch {
            favoriteError = error.localizedDescription
        }
        listBusy = false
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
        _ = type
        _ = source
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
