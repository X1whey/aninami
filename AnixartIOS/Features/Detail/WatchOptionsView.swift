import SwiftUI

/// Запоминает последнюю выбранную озвучку для каждого релиза.
enum LastVoiceStore {
    private static func key(_ releaseID: Int) -> String { "anixart.lastVoice.\(releaseID)" }

    static func last(releaseID: Int) -> Int? {
        let value = UserDefaults.standard.integer(forKey: key(releaseID))
        return value > 0 ? value : nil
    }

    static func save(releaseID: Int, typeID: Int) {
        UserDefaults.standard.set(typeID, forKey: key(releaseID))
    }
}

/// Отметки просмотра для Animelib: сервер их не хранит, держим локально.
enum LocalWatchedStore {
    private static func key(_ releaseID: Int) -> String { "anixart.animelib.watched.\(releaseID)" }

    static func watched(releaseID: Int) -> Set<Int> {
        let list = UserDefaults.standard.array(forKey: key(releaseID)) as? [Int] ?? []
        return Set(list)
    }

    static func toggle(releaseID: Int, position: Int) {
        var set = watched(releaseID: releaseID)
        if set.contains(position) { set.remove(position) } else { set.insert(position) }
        UserDefaults.standard.set(Array(set), forKey: key(releaseID))
    }
}

/// Экран «Выберите вариант» как в Anixart: все озвучки и субтитры релиза.
/// Последняя выбранная озвучка помечается и запоминается для этого релиза.
struct WatchOptionsView: View {
    let release: Release

    @EnvironmentObject private var settings: SettingsStore
    @State private var types: [ReleaseType] = []
    @State private var isLoading = true
    @State private var errorText: String?
    @State private var filter: VoiceFilter = .all
    @State private var lastTypeID: Int?

    private let api = AnixartAPI()

    enum VoiceFilter: String, CaseIterable {
        case all = "Все"
        case voice = "Озвучки"
        case subs = "Субтитры"
    }

    private var filtered: [ReleaseType] {
        switch filter {
        case .all: return types
        case .voice: return types.filter { !$0.isSubtitles }
        case .subs: return types.filter { $0.isSubtitles }
        }
    }

    var body: some View {
        ZStack {
            ThemeBackground()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    chipRow
                        .padding(.top, 8)
                        .padding(.bottom, 12)
                    if isLoading && types.isEmpty {
                        ProgressView()
                            .tint(settings.theme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    } else if let errorText {
                        LoadStateView(message: errorText) { Task { await load() } }
                    } else if filtered.isEmpty {
                        Text("Для этого релиза нет доступных озвучек.")
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.65))
                            .padding(.horizontal, 16)
                            .padding(.top, 24)
                    } else {
                        ForEach(filtered) { type in
                            NavigationLink {
                                WatchEpisodesView(release: release, type: type)
                            } label: {
                                voiceRow(type)
                            }
                            .buttonStyle(.plain)
                            .simultaneousGesture(TapGesture().onEnded {
                                LastVoiceStore.save(releaseID: release.id, typeID: type.id)
                            })
                            Divider()
                                .overlay(Color.white.opacity(0.07))
                                .padding(.leading, 88)
                        }
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Выберите вариант")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await load() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                }
                .accessibilityLabel("Обновить")
            }
        }
        .task {
            lastTypeID = LastVoiceStore.last(releaseID: release.id)
            if types.isEmpty { await load() }
        }
    }

    private var chipRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(VoiceFilter.allCases, id: \.self) { item in
                    Button {
                        filter = item
                    } label: {
                        HStack(spacing: 6) {
                            if filter == item {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                            }
                            Text(item.rawValue)
                                .font(.system(size: 14, weight: filter == item ? .semibold : .regular))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 38)
                        .background(
                            Capsule().fill(filter == item ? settings.theme.accent.opacity(0.28) : Color.white.opacity(0.06))
                        )
                        .overlay(
                            Capsule().strokeBorder(
                                filter == item ? settings.theme.accent.opacity(0.7) : Color.white.opacity(0.12),
                                lineWidth: 1
                            )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func voiceRow(_ type: ReleaseType) -> some View {
        HStack(spacing: 14) {
            Group {
                if let url = type.iconURL {
                    AsyncImage(url: url, transaction: Transaction(animation: .easeIn(duration: 0.2))) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFill()
                        } else {
                            voicePlaceholder(type)
                        }
                    }
                } else {
                    voicePlaceholder(type)
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(type.name)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if lastTypeID == type.id {
                        Text("в прошлый раз")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(settings.theme.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(settings.theme.accent.opacity(0.15), in: Capsule())
                    }
                }
                Text(type.isSubtitles ? "Субтитры · \(type.episodesText)" : type.episodesText)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.6))
            }

            Spacer(minLength: 8)

            if let views = type.viewsText {
                HStack(spacing: 4) {
                    Text(views)
                        .font(.system(size: 13, weight: .medium))
                    Image(systemName: "eye")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(.white.opacity(0.5))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func voicePlaceholder(_ type: ReleaseType) -> some View {
        Text(String(type.name.prefix(1)).uppercased())
            .font(.system(size: 22, weight: .bold))
            .foregroundStyle(.white.opacity(0.8))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(0.08))
    }

    private func load() async {
        isLoading = true
        errorText = nil
        do {
            types = try await api.types(releaseID: release.id)
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }
}

/// Источник + серии выбранной озвучки. Доступны только Kodik и Animelib.
struct WatchEpisodesView: View {
    let release: Release
    let type: ReleaseType

    @EnvironmentObject private var settings: SettingsStore
    @State private var sources: [ReleaseSource] = []
    @State private var selectedSource: ReleaseSource?
    @State private var episodes: [ReleaseEpisode] = []
    @State private var isLoading = true
    @State private var errorText: String?
    @State private var watchedLocal: Set<Int> = []
    @State private var watchBusy = false
    @State private var playerRoute: PlayerRoute?
    @State private var toastText: String?

    private let api = AnixartAPI()
    private let history = HistoryStore.shared

    var body: some View {
        ZStack {
            ThemeBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    typeHeader
                    if sources.count > 1 { sourceRow }
                    if isLoading && episodes.isEmpty {
                        ProgressView()
                            .tint(settings.theme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    } else if let errorText {
                        LoadStateView(message: errorText) { Task { await reloadEpisodes() } }
                    } else if episodes.isEmpty {
                        Text("Список серий пуст.")
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.65))
                            .padding(.horizontal, 16)
                    } else {
                        SectionTitle(text: "Серии")
                            .padding(.horizontal, -16)
                        episodeGrid
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            if let toastText {
                VStack {
                    Spacer()
                    Text(toastText)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Color.black.opacity(0.8), in: Capsule())
                        .padding(.bottom, 26)
                }
                .transition(.opacity)
            }
        }
        .navigationTitle(type.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadSources() }
        .fullScreenCover(item: $playerRoute, onDismiss: {
            watchedLocal = LocalWatchedStore.watched(releaseID: release.id)
            Task { await reloadEpisodes() }
        }) { route in
            PlayerView(route: route)
        }
    }

    private var typeHeader: some View {
        HStack(spacing: 12) {
            Group {
                if let url = type.iconURL {
                    AsyncImage(url: url) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFill()
                        } else {
                            Color.white.opacity(0.08)
                        }
                    }
                } else {
                    Color.white.opacity(0.08)
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(type.name)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                Text(type.isSubtitles ? "Субтитры" : "Озвучка")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
            }
            Spacer()
        }
    }

    private var sourceRow: some View {
        HStack(spacing: 8) {
            ForEach(sources) { source in
                Button {
                    guard selectedSource?.id != source.id else { return }
                    Task { await selectSource(source) }
                } label: {
                    Text(source.name)
                        .font(.system(size: 13, weight: selectedSource?.id == source.id ? .semibold : .regular))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(
                            Capsule().fill(selectedSource?.id == source.id ? settings.theme.accent.opacity(0.9) : Color.white.opacity(0.08))
                        )
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
    }

    private var episodeGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 5)
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(episodes) { episode in
                let watched = watchedOverride(episode)
                let progress = history.progress(
                    releaseID: release.id, typeID: type.id,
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

    private func watchedOverride(_ episode: ReleaseEpisode) -> Bool {
        if selectedSource?.id == AnimelibAPI.sourceID {
            return watchedLocal.contains(episode.position)
        }
        return episode.isWatched ?? false
    }

    private func toggleWatched(_ episode: ReleaseEpisode, watched: Bool) async {
        if selectedSource?.id == AnimelibAPI.sourceID {
            LocalWatchedStore.toggle(releaseID: release.id, position: episode.position)
            watchedLocal = LocalWatchedStore.watched(releaseID: release.id)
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
            await reloadEpisodes()
        } catch {
            showToast(error.localizedDescription)
        }
        watchBusy = false
    }

    private func showToast(_ text: String) {
        withAnimation(.smooth(duration: 0.25)) { toastText = text }
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            withAnimation(.smooth(duration: 0.25)) { toastText = nil }
        }
    }

    private func loadSources() async {
        isLoading = true
        errorText = nil
        watchedLocal = LocalWatchedStore.watched(releaseID: release.id)
        do {
            let all = try await api.sources(releaseID: release.id, typeID: type.id)
            var loaded = all.filter { $0.name.lowercased().contains("kodik") }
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
            sources = loaded
            if let first = loaded.first {
                selectedSource = first
                await reloadEpisodes()
            } else {
                errorText = "Для этой озвучки нет источников."
            }
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }

    private func selectSource(_ source: ReleaseSource) async {
        selectedSource = source
        episodes = []
        await reloadEpisodes()
    }

    private func reloadEpisodes() async {
        guard let source = selectedSource else { return }
        isLoading = true
        do {
            let loaded: [ReleaseEpisode]
            if source.id == AnimelibAPI.sourceID {
                loaded = try await AnimelibAPI.episodes(title: release.title, originalTitle: release.originalTitle)
            } else {
                loaded = try await api.episodes(releaseID: release.id, typeID: type.id, sourceID: source.id)
            }
            if selectedSource?.id == source.id {
                episodes = loaded.sorted { $0.position < $1.position }
                errorText = nil
            }
        } catch {
            if selectedSource?.id == source.id {
                errorText = error.localizedDescription
            }
        }
        isLoading = false
    }

    private func openPlayer(position: Int) {
        guard let source = selectedSource, !episodes.isEmpty else { return }
        playerRoute = PlayerRoute(
            release: release, type: type, source: source,
            episodes: episodes, startPosition: position
        )
    }
}
