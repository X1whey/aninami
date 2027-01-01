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
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }
}

/// Строка статистики добавления: какая озвучка, какой источник и когда добавили серию.
struct EpisodeUpdateItem: Decodable, Identifiable, Hashable {
    let lastEpisodeUpdateDate: Int?
    let lastEpisodeUpdateName: String?
    let lastEpisodeSourceUpdateName: String?
    let lastEpisodeTypeUpdateName: String?

    var id: String {
        "\(lastEpisodeUpdateDate ?? 0)-\(lastEpisodeUpdateName ?? "")-\(lastEpisodeSourceUpdateName ?? "")-\(lastEpisodeTypeUpdateName ?? "")"
    }
}

/// Экран «Статистика добавления»: история, когда и какая озвучка добавила серии.
struct EpisodeUpdatesView: View {
    let release: Release

    @EnvironmentObject private var settings: SettingsStore
    @State private var items: [EpisodeUpdateItem] = []
    @State private var isLoading = true
    @State private var errorText: String?

    private let api = AnixartAPI()

    var body: some View {
        ZStack {
            ThemeBackground()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if isLoading && items.isEmpty {
                        ProgressView()
                            .tint(settings.theme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    } else if let errorText {
                        LoadStateView(message: errorText) { Task { await load() } }
                    } else if items.isEmpty {
                        Text("Пока нет добавленных серий.")
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.65))
                            .padding(.horizontal, 16)
                            .padding(.top, 24)
                    } else {
                        ForEach(items) { item in
                            updateRow(item)
                        }
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Статистика добавления")
        .navigationBarTitleDisplayMode(.inline)
        .task { if items.isEmpty { await load() } }
    }

    private func updateRow(_ item: EpisodeUpdateItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(hex: 0x4CAF50))
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 4) {
                Text(attributedTitle(item))
                    .font(.system(size: 16))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                Text(Self.dateText(item.lastEpisodeUpdateDate))
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.55))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func attributedTitle(_ item: EpisodeUpdateItem) -> AttributedString {
        let episode = item.lastEpisodeUpdateName ?? ""
        let voice = item.lastEpisodeTypeUpdateName ?? ""
        let source = item.lastEpisodeSourceUpdateName ?? ""
        var result = AttributedString("\(episode), вариант ")
        var voicePart = AttributedString(voice)
        voicePart.font = .system(size: 16, weight: .bold)
        result += voicePart
        result += AttributedString(", источник ")
        var sourcePart = AttributedString(source)
        sourcePart.font = .system(size: 16, weight: .bold)
        result += sourcePart
        return result
    }

    private static func dateText(_ timestamp: Int?) -> String {
        guard let timestamp, timestamp > 0 else { return "" }
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
        let calendar = Calendar.current
        let now = Date()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        formatter.dateFormat = sameYear ? "d MMM 'в' HH:mm" : "d MMM yyyy 'в' HH:mm"
        return formatter.string(from: date)
    }

    private func load() async {
        isLoading = true
        errorText = nil
        do {
            items = try await api.episodeUpdates(releaseID: release.id, page: 0)
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }
}

/// Вертикальный список серий выбранной озвучки как в Anixart:
/// шапка «Выберите серию» с источником, стрелки порядка, история добавления,
/// меню «Установить все серии / Все серии просмотрены / Снять все отметки».
/// По нажатию на серию всплывает окно «Выберите источник» с карточками Kodik и Animelib.
struct WatchEpisodesView: View {
    let release: Release
    let type: ReleaseType

    @EnvironmentObject private var settings: SettingsStore
    @State private var kodikSource: ReleaseSource?
    @State private var listSource: ReleaseSource?
    @State private var episodes: [ReleaseEpisode] = []
    @State private var isLoading = true
    @State private var errorText: String?
    @State private var popupEpisode: ReleaseEpisode?
    @State private var animelibConnected = AnimelibTokenStore.token != nil
    @State private var showAnimelibLogin = false
    @State private var resolving = false
    @State private var watchBusy = false
    @State private var watchedLocal: Set<Int> = []
    @State private var playerRoute: PlayerRoute?
    @State private var toastText: String?
    @State private var reversed = false
    @State private var showUpdates = false
    @State private var askAlways = UserDefaults.standard.object(forKey: "anixart.askSourceAlways") as? Bool ?? true

    private let api = AnixartAPI()
    private let history = HistoryStore.shared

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
                        ForEach(orderedEpisodes) { episode in
                            episodeRow(episode)
                        }
                    }
                }
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            if popupEpisode != nil {
                sourceDialog
            }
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
            ToolbarItem(placement: .principal) {
                VStack(spacing: 1) {
                    Text("Выберите серию")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("Источник \(listSource?.name ?? "Kodik")")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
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
                Button {
                    showUpdates = true
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                }
                .accessibilityLabel("История добавления")
                Menu {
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
        .navigationDestination(isPresented: $showUpdates) {
            EpisodeUpdatesView(release: release)
        }
        .task {
            reversed = UserDefaults.standard.bool(forKey: "anixart.episodeReversed.\(release.id)")
            await loadList()
        }
        .sheet(isPresented: $showAnimelibLogin, onDismiss: {
            animelibConnected = AnimelibTokenStore.token != nil
            if episodes.isEmpty { Task { await loadList() } }
        }) {
            AnimelibLoginView()
        }
        .fullScreenCover(item: $playerRoute, onDismiss: {
            watchedLocal = LocalWatchedStore.watched(releaseID: release.id)
            Task { await loadList() }
        }) { route in
            PlayerView(route: route)
        }
    }

    private func episodeRow(_ episode: ReleaseEpisode) -> some View {
        let watched = isWatched(episode)
        let progress = history.progress(
            releaseID: release.id, typeID: type.id,
            sourceID: listSource?.id ?? 0, position: episode.position
        )
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    episodeTapped(episode)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(episode.title)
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

                Menu {
                    Button {
                        episodeTapped(episode)
                    } label: {
                        Label("Смотреть", systemImage: "play.fill")
                    }
                    Button {
                        Task { await toggleWatched(episode, watched: watched) }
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

    // MARK: - Окно «Выберите источник» как «Выберите плеер» в Anixart

    private var sourceDialog: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .onTapGesture { popupEpisode = nil }
            VStack(alignment: .leading, spacing: 0) {
                Text("Выберите источник")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.top, 22)
                    .padding(.bottom, 16)

                VStack(spacing: 12) {
                    sourceOption(
                        title: "Kodik",
                        subtitle: "Основной источник Anixart.",
                        available: kodikSource != nil,
                        selected: dialogSourceID == kodikSource?.id
                    ) {
                        dialogSourceID = kodikSource?.id
                    }
                    sourceOption(
                        title: "Animelib",
                        subtitle: animelibConnected ? "Качество до 4К." : "Нужен вход в аккаунт Animelib.",
                        available: true,
                        selected: dialogSourceID == AnimelibAPI.sourceID
                    ) {
                        dialogSourceID = AnimelibAPI.sourceID
                    }
                }
                .padding(.horizontal, 20)

                Button {
                    askAlways.toggle()
                    UserDefaults.standard.set(askAlways, forKey: "anixart.askSourceAlways")
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: askAlways ? "checkmark.square.fill" : "square")
                            .font(.system(size: 20))
                            .foregroundStyle(askAlways ? settings.theme.accent : Color.white.opacity(0.5))
                        Text("Спрашивать всегда")
                            .font(.system(size: 16))
                            .foregroundStyle(.white)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 20)
                .padding(.top, 18)

                HStack {
                    Spacer()
                    Button {
                        continueFromDialog()
                    } label: {
                        Text("Продолжить")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(resolving ? Color.white.opacity(0.4) : settings.theme.accent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.plain)
                    .disabled(resolving || dialogSourceID == nil)
                }
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 10)
            }
            .frame(maxWidth: 340)
            .background(Color(hex: 0x1C1C20), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
            )
            .padding(.horizontal, 24)
        }
    }

    @State private var dialogSourceID: Int?

    private func sourceOption(title: String, subtitle: String, available: Bool, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(title)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(settings.theme.accent)
                    }
                }
                Text(subtitle)
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.55))
                    .multilineTextAlignment(.leading)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(selected ? 0.08 : 0.04), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(selected ? settings.theme.accent.opacity(0.8) : Color.white.opacity(0.12), lineWidth: 1)
            )
            .opacity(available ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(!available)
    }

    private func episodeTapped(_ episode: ReleaseEpisode) {
        if !askAlways, let saved = UserDefaults.standard.object(forKey: "anixart.preferredSource") as? Int {
            if saved == AnimelibAPI.sourceID {
                popupEpisode = episode
                dialogSourceID = AnimelibAPI.sourceID
                Task { await openAnimelib() }
                return
            }
            if let kodik = kodikSource, saved == kodik.id {
                popupEpisode = episode
                openKodik()
                return
            }
        }
        dialogSourceID = kodikSource != nil ? kodikSource?.id : (animelibConnected ? AnimelibAPI.sourceID : nil)
        popupEpisode = episode
    }

    private func continueFromDialog() {
        guard let episode = popupEpisode, let chosen = dialogSourceID else { return }
        UserDefaults.standard.set(chosen, forKey: "anixart.preferredSource")
        if chosen == AnimelibAPI.sourceID {
            if animelibConnected {
                Task { await openAnimelib() }
            } else {
                popupEpisode = nil
                showAnimelibLogin = true
            }
            return
        }
        if let kodik = kodikSource, chosen == kodik.id {
            popupEpisode = episode
            openKodik()
        }
    }

    private func isWatched(_ episode: ReleaseEpisode) -> Bool {
        if listSource?.id == AnimelibAPI.sourceID {
            return watchedLocal.contains(episode.position)
        }
        return episode.isWatched ?? false
    }

    private func toggleWatched(_ episode: ReleaseEpisode, watched: Bool) async {
        if listSource?.id == AnimelibAPI.sourceID {
            LocalWatchedStore.toggle(releaseID: release.id, position: episode.position)
            watchedLocal = LocalWatchedStore.watched(releaseID: release.id)
            return
        }
        guard !watchBusy, let source = listSource else { return }
        watchBusy = true
        do {
            if watched {
                try await api.markUnwatched(releaseID: release.id, sourceID: source.id, position: episode.position)
            } else {
                try await api.markWatched(releaseID: release.id, sourceID: source.id, position: episode.position)
            }
            await loadList()
        } catch {
            showToast(error.localizedDescription)
        }
        watchBusy = false
    }

    private func markAll(watched: Bool) async {
        guard !episodes.isEmpty else { return }
        if listSource?.id == AnimelibAPI.sourceID {
            LocalWatchedStore.setAll(releaseID: release.id, positions: episodes.map { $0.position }, watched: watched)
            watchedLocal = LocalWatchedStore.watched(releaseID: release.id)
            return
        }
        guard let source = listSource else { return }
        if watched, TokenStore.read() == nil {
            showToast("Войдите в аккаунт, чтобы отмечать серии.")
            return
        }
        do {
            if watched {
                try await api.markAllWatched(releaseID: release.id, sourceID: source.id)
            } else {
                try await api.markAllUnwatched(releaseID: release.id, sourceID: source.id)
            }
            await loadList()
        } catch {
            showToast(error.localizedDescription)
        }
    }

    private func openKodik() {
        guard let episode = popupEpisode, let source = kodikSource, !episodes.isEmpty else { return }
        popupEpisode = nil
        playerRoute = PlayerRoute(
            release: release, type: type, source: source,
            episodes: episodes, startPosition: episode.position
        )
    }

    private func openAnimelib() async {
        guard let episode = popupEpisode, !resolving else { return }
        resolving = true
        do {
            let loaded = try await AnimelibAPI.episodes(title: release.title, originalTitle: release.originalTitle)
            let sorted = loaded.sorted { $0.position < $1.position }
            guard let match = sorted.first(where: { $0.position == episode.position }) else {
                resolving = false
                showToast("Этой серии нет в Animelib")
                return
            }
            popupEpisode = nil
            playerRoute = PlayerRoute(
                release: release, type: type, source: animelibSource,
                episodes: sorted, startPosition: match.position
            )
        } catch {
            showToast(error.localizedDescription)
        }
        resolving = false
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
        do {
            let sources = try await api.sources(releaseID: release.id, typeID: type.id)
            if let kodik = sources.first(where: { $0.name.lowercased().contains("kodik") }) {
                let loaded = try await api.episodes(releaseID: release.id, typeID: type.id, sourceID: kodik.id)
                kodikSource = kodik
                listSource = kodik
                episodes = loaded.sorted { $0.position < $1.position }
            } else if animelibConnected {
                let loaded = try await AnimelibAPI.episodes(title: release.title, originalTitle: release.originalTitle)
                listSource = animelibSource
                episodes = loaded.sorted { $0.position < $1.position }
            } else {
                errorText = "Для этой озвучки нет источников."
            }
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }
}
