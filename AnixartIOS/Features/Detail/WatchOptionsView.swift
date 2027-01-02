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

    static func setAll(releaseID: Int, positions: [Int], watched: Bool) {
        UserDefaults.standard.set(watched ? positions : [], forKey: key(releaseID))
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
            if types.isEmpty { throw APIError.emptyResponse }
        } catch {
            let cached = await MainActor.run { OfflineStore.shared.cachedTypes(releaseID: release.id) }
            if !cached.isEmpty {
                types = cached
                errorText = nil
            } else {
                errorText = error.localizedDescription
            }
        }
        isLoading = false
    }
}

/// Вертикальный список серий выбранной озвучки как в Anixart:
/// стрелки меняют порядок, меню в три точки отмечает все серии,
/// тап по серии запускает Animelib (Kodik выключен).
/// Серии можно скачать с Animelib в выбранном качестве и смотреть без интернета.
struct WatchEpisodesView: View {
    let release: Release
    let type: ReleaseType

    @EnvironmentObject private var settings: SettingsStore
    @ObservedObject private var offline = OfflineStore.shared
    @State private var listSource: ReleaseSource?
    @State private var episodes: [ReleaseEpisode] = []
    @State private var isLoading = true
    @State private var errorText: String?
    @State private var animelibConnected = AnimelibTokenStore.token != nil
    @State private var showAnimelibLogin = false
    @State private var pendingAnimelibPosition: Int?
    @State private var resolving = false
    @State private var loadingQualities = false
    @State private var watchedLocal: Set<Int> = []
    @State private var playerRoute: PlayerRoute?
    @State private var toastText: String?
    @State private var reversed = false
    @State private var downloadPicker: DownloadPicker?

    private let history = HistoryStore.shared

    private struct DownloadPicker: Identifiable {
        let id = UUID()
        let episode: ReleaseEpisode
        let all: Bool
        let qualities: [Int]
    }

    private var animelibSource: ReleaseSource {
        ReleaseSource(id: AnimelibAPI.sourceID, name: AnimelibAPI.sourceName,
                      episodesCount: nil, quality: 2160, isViewed: nil, pinned: nil)
    }

    private var orderedEpisodes: [ReleaseEpisode] {
        let sorted = episodes.sorted { $0.position < $1.position }
        return reversed ? sorted.reversed() : sorted
    }

    var body: some View {
        ZStack {
            ThemeBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if isLoading && episodes.isEmpty {
                        ProgressView()
                            .tint(settings.theme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    } else if !animelibConnected && episodes.isEmpty {
                        animelibLoginPrompt
                    } else if let errorText {
                        LoadStateView(message: errorText) { Task { await loadList() } }
                    } else if episodes.isEmpty {
                        Text("Список серий пуст.")
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.65))
                            .padding(.horizontal, 16)
                            .padding(.top, 24)
                    } else {
                        Text(type.name)
                            .font(.system(size: 30, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.top, 8)
                            .padding(.bottom, 12)
                        if loadingQualities {
                            HStack(spacing: 8) {
                                ProgressView().tint(settings.theme.accent)
                                Text("Получаю качество…")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.white.opacity(0.65))
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                        }
                        ForEach(orderedEpisodes) { episode in
                            episodeRow(episode)
                        }
                    }
                }
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            if let toastText {
                VStack {
                    Spacer()
                    Text(toastText)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Color.black.opacity(0.8), in: Capsule())
                        .padding(.horizontal, 24)
                        .padding(.bottom, 26)
                }
                .transition(.opacity)
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    reversed.toggle()
                    UserDefaults.standard.set(reversed, forKey: "anixart.episodeReversed.\(release.id)")
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                }
                .accessibilityLabel("Порядок серий")
                Menu {
                    Button {
                        downloadAll()
                    } label: {
                        Label("Установить все серии", systemImage: "arrow.down.to.line")
                    }
                    Button {
                        Task { await markAll(watched: true) }
                    } label: {
                        Label("Все серии просмотрены", systemImage: "checkmark.circle")
                    }
                    Button {
                        Task { await markAll(watched: false) }
                    } label: {
                        Label("Снять все отметки", systemImage: "eye.slash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 28, height: 28)
                }
            }
        }
        .task {
            reversed = UserDefaults.standard.bool(forKey: "anixart.episodeReversed.\(release.id)")
            await loadList()
        }
        .sheet(isPresented: $showAnimelibLogin, onDismiss: {
            animelibConnected = AnimelibTokenStore.token != nil
            let position = pendingAnimelibPosition
            pendingAnimelibPosition = nil
            if animelibConnected {
                Task {
                    await loadList()
                    if let position, let episode = episodes.first(where: { $0.position == position }) {
                        openAnimelibNow(episode)
                    }
                }
            }
        }) {
            AnimelibLoginView()
        }
        .confirmationDialog(
            "Выберите качество",
            isPresented: Binding(
                get: { downloadPicker != nil },
                set: { if !$0 { downloadPicker = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let picker = downloadPicker {
                ForEach(picker.qualities, id: \.self) { height in
                    Button(qualityTitle(height)) {
                        applyDownload(episode: picker.episode, all: picker.all, height: height)
                        downloadPicker = nil
                    }
                }
                Button("Отмена", role: .cancel) { downloadPicker = nil }
            }
        }
        .fullScreenCover(item: $playerRoute, onDismiss: {
            watchedLocal = LocalWatchedStore.watched(releaseID: release.id)
            Task { await loadList() }
        }) { route in
            PlayerView(route: route)
        }
    }

    private var animelibLoginPrompt: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Серии доступны через Animelib")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
            Text("Kodik отключён. Войдите в аккаунт Animelib, чтобы смотреть и скачивать серии.")
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.7))
            Button {
                showAnimelibLogin = true
            } label: {
                Text("Войти в Animelib")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 11)
                    .background(settings.theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .padding(.horizontal, 16)
        .padding(.top, 28)
    }

    private func episodeRow(_ episode: ReleaseEpisode) -> some View {
        let watched = isWatched(episode)
        let sourceID = AnimelibAPI.sourceID
        let progress = history.progress(
            releaseID: release.id, typeID: type.id,
            sourceID: sourceID, position: episode.position
        )
        let isDownloaded = offline.isDownloaded(releaseID: release.id, typeID: type.id, sourceID: sourceID, position: episode.position)
        let isDownloading = offline.isDownloading(releaseID: release.id, typeID: type.id, sourceID: sourceID, position: episode.position)
        let downloadProgress = offline.downloadProgress(releaseID: release.id, typeID: type.id, sourceID: sourceID, position: episode.position)
        let downloadFailed = offline.didFail(releaseID: release.id, typeID: type.id, sourceID: sourceID, position: episode.position)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    episodeTapped(episode)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(offlineEpisodeTitle(position: episode.position, name: episode.name))
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white.opacity(watched ? 0.55 : 1))
                            .lineLimit(1)
                        if watched {
                            Text("Просмотрено")
                                .font(.system(size: 11))
                                .foregroundStyle(settings.theme.accent.opacity(0.9))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                downloadControl(episode, sourceID: sourceID, isDownloaded: isDownloaded, isDownloading: isDownloading, progress: downloadProgress, failed: downloadFailed)

                Menu {
                    Button {
                        episodeTapped(episode)
                    } label: {
                        Label("Смотреть", systemImage: "play.fill")
                    }
                    if isDownloaded {
                        Button(role: .destructive) {
                            offline.delete(releaseID: release.id, typeID: type.id, sourceID: sourceID, position: episode.position)
                        } label: {
                            Label("Удалить скачанное", systemImage: "trash")
                        }
                    } else {
                        Button {
                            startDownload(episode)
                        } label: {
                            Label("Скачать серию", systemImage: "arrow.down.to.line")
                        }
                    }
                    Button {
                        toggleWatched(episode, watched: watched)
                    } label: {
                        Label(watched ? "Снять отметку" : "Отметить просмотренной",
                              systemImage: watched ? "eye.slash" : "checkmark.circle")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(width: 36, height: 44)
                        .contentShape(Rectangle())
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            if let progress, progress > 0, !watched {
                GeometryReader { geo in
                    Rectangle()
                        .fill(settings.theme.accent)
                        .frame(width: geo.size.width * CGFloat(min(max(progress, 0), 1)), height: 2)
                }
                .frame(height: 2)
                .padding(.horizontal, 16)
            }
            Divider()
                .overlay(Color.white.opacity(0.07))
                .padding(.leading, 16)
        }
    }

    @ViewBuilder
    private func downloadControl(_ episode: ReleaseEpisode, sourceID: Int, isDownloaded: Bool, isDownloading: Bool, progress: Double?, failed: Bool) -> some View {
        if isDownloading {
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.18), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: CGFloat(min(max(progress ?? 0, 0), 1)))
                    .stroke(settings.theme.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "arrow.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .frame(width: 22, height: 22)
            .frame(width: 36, height: 44)
        } else {
            Button {
                if isDownloaded {
                    offline.delete(releaseID: release.id, typeID: type.id, sourceID: sourceID, position: episode.position)
                } else {
                    startDownload(episode)
                }
            } label: {
                Image(systemName: isDownloaded ? "checkmark.circle.fill" : (failed ? "exclamationmark.circle" : "arrow.down.to.line"))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(isDownloaded ? settings.theme.accent : (failed ? Color.red.opacity(0.9) : Color.white.opacity(0.55)))
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isDownloaded ? "Удалить скачанное" : "Скачать серию")
        }
    }

    // MARK: - Действия

    private func episodeTapped(_ episode: ReleaseEpisode) {
        if animelibConnected {
            openAnimelibNow(episode)
        } else {
            pendingAnimelibPosition = episode.position
            showAnimelibLogin = true
        }
    }

    private func openAnimelibNow(_ episode: ReleaseEpisode) {
        guard !resolving, !episodes.isEmpty else { return }
        guard let match = episodes.first(where: { $0.position == episode.position }) else {
            showToast("Этой серии нет в Animelib")
            return
        }
        playerRoute = PlayerRoute(
            release: release, type: type, source: animelibSource,
            episodes: episodes.sorted { $0.position < $1.position }, startPosition: match.position
        )
    }

    private func episodeID(_ episode: ReleaseEpisode) -> Int? {
        guard let raw = episode.url else { return nil }
        return Int(raw.components(separatedBy: "/").last ?? "")
    }

    private func qualityTitle(_ height: Int) -> String {
        if height >= 2160 { return "4K" }
        if height >= 1440 { return "1440p" }
        return height > 0 ? "\(height)p" : "Авто"
    }

    private func startDownload(_ episode: ReleaseEpisode) {
        guard !loadingQualities else { return }
        if !animelibConnected {
            pendingAnimelibPosition = episode.position
            showAnimelibLogin = true
            return
        }
        Task { await askQuality(for: episode, all: false) }
    }

    private func downloadAll() {
        guard !loadingQualities else { return }
        if !animelibConnected {
            pendingAnimelibPosition = nil
            showAnimelibLogin = true
            return
        }
        guard let first = episodes.sorted(by: { $0.position < $1.position }).first else { return }
        Task { await askQuality(for: first, all: true) }
    }

    /// Спрашивает у Animelib доступные качества серии и показывает выбор.
    private func askQuality(for episode: ReleaseEpisode, all: Bool) async {
        guard let id = episodeID(episode) else {
            showToast("Не удалось получить ссылку на серию.")
            return
        }
        loadingQualities = true
        do {
            let stream = try await AnimelibAPI.stream(episodeID: id, preferredTeam: type.name)
            loadingQualities = false
            var heights = Array(Set(stream.qualities
                .filter { !$0.url.absoluteString.lowercased().contains(".m3u8") }
                .map { $0.height }))
            // 1080p всегда первым и по умолчанию, остальные — по убыванию.
            heights.sort { a, b in
                if a == 1080 { return b != 1080 }
                if b == 1080 { return false }
                return a > b
            }
            if heights.isEmpty {
                showToast("У этой серии нет доступного качества.")
                return
            }
            if heights.count == 1 {
                applyDownload(episode: episode, all: all, height: heights[0])
            } else {
                downloadPicker = DownloadPicker(episode: episode, all: all, qualities: heights)
            }
        } catch {
            loadingQualities = false
            showToast(error.localizedDescription)
        }
    }

    private func applyDownload(episode: ReleaseEpisode, all: Bool, height: Int) {
        let source = animelibSource
        let label = qualityTitle(height)
        if all {
            let missing = episodes.filter {
                !offline.isDownloaded(releaseID: release.id, typeID: type.id, sourceID: source.id, position: $0.position)
                    && !offline.isDownloading(releaseID: release.id, typeID: type.id, sourceID: source.id, position: $0.position)
            }
            if missing.isEmpty {
                showToast("Все серии уже скачаны")
                return
            }
            for item in missing {
                offline.download(release: release, type: type, source: source, episode: item, height: height)
            }
            showToast("Скачиваю серии: \(missing.count), \(label)")
        } else {
            offline.download(release: release, type: type, source: source, episode: episode, height: height)
            showToast("Скачиваю: \(label)")
        }
    }

    private func isWatched(_ episode: ReleaseEpisode) -> Bool {
        watchedLocal.contains(episode.position)
    }

    private func toggleWatched(_ episode: ReleaseEpisode, watched: Bool) {
        LocalWatchedStore.toggle(releaseID: release.id, position: episode.position)
        watchedLocal = LocalWatchedStore.watched(releaseID: release.id)
    }

    private func markAll(watched: Bool) async {
        guard !episodes.isEmpty else { return }
        LocalWatchedStore.setAll(releaseID: release.id, positions: episodes.map { $0.position }, watched: watched)
        watchedLocal = LocalWatchedStore.watched(releaseID: release.id)
    }

    private func showToast(_ text: String) {
        withAnimation(.smooth(duration: 0.25)) { toastText = text }
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            withAnimation(.smooth(duration: 0.25)) { toastText = nil }
        }
    }

    private func loadList() async {
        isLoading = true
        errorText = nil
        animelibConnected = AnimelibTokenStore.token != nil
        watchedLocal = LocalWatchedStore.watched(releaseID: release.id)
        if animelibConnected {
            do {
                let loaded = try await AnimelibAPI.episodes(title: release.title, originalTitle: release.originalTitle)
                listSource = animelibSource
                episodes = loaded.sorted { $0.position < $1.position }
            } catch {
                if let cached = offline.cachedSource(releaseID: release.id, typeID: type.id) {
                    listSource = cached
                    episodes = offline.cachedEpisodes(releaseID: release.id, typeID: type.id, sourceID: cached.id)
                } else {
                    errorText = error.localizedDescription
                }
            }
        } else {
            episodes = []
        }
        isLoading = false
    }
}
