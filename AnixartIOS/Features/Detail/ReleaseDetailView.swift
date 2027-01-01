import SwiftUI

struct PlayerRoute: Identifiable {
    let id = UUID()
    let release: Release
    let type: ReleaseType
    let source: ReleaseSource
    let episodes: [ReleaseEpisode]
    let startPosition: Int
}

/// Карточка релиза как в Anixart: постер, название, кнопки списка/закладки/комментариев
/// и кнопка «Воспроизвести». Выбор озвучки, источника и серий — на отдельном экране
/// «Выберите вариант», который открывается по этой кнопке.
struct ReleaseDetailView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var settings: SettingsStore

    @State private var release: Release
    @State private var isFavorite: Bool
    @State private var favoriteBusy = false
    @State private var favoriteError: String?
    @State private var listStatus: Int?
    @State private var listBusy = false
    @State private var showComments = false
    @State private var showWatch = false
    @State private var descriptionExpanded = false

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
                        playEnabled: true,
                        onSelectList: { list in Task { await selectList(list) } },
                        onToggleFavorite: { Task { await toggleFavorite() } },
                        onComments: { showComments = true },
                        onPlay: { showWatch = true }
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
        .navigationDestination(isPresented: $showWatch) {
            WatchOptionsView(release: release)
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
                        .background(Color.white.opacity(0.08), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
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

    // MARK: - Загрузка

    private func loadDetails() async {
        do {
            let full = try await api.release(id: release.id)
            release = full
            isFavorite = release.isFavorite ?? isFavorite
            listStatus = release.profileListStatus
        } catch {
            // Карточка уже открыта с данными из списка, ошибка обновления не критична.
        }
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
}
