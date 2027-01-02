import SwiftUI
import UIKit

/// Постер, который умеет показывать и скачанный файл из памяти, и обычный адрес.
struct OfflinePoster: View {
    let url: URL?
    var cornerRadius: CGFloat = 14

    var body: some View {
        Group {
            if let url, url.isFileURL, let image = UIImage(contentsOfFile: url.path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                PosterImage(url: url, cornerRadius: 0)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// Заголовок серии с номером впереди: «1: фантом».
func offlineEpisodeTitle(position: Int, name: String?) -> String {
    let raw = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    if raw.isEmpty { return "Серия \(position)" }
    if raw.range(of: "^\\d+\\s*:", options: .regularExpression) != nil { return raw }
    return "\(position): \(raw)"
}

/// Главная без интернета в том же оформлении, что и обычная: чипы, «Популярное», сетка постеров.
struct HomeOfflineView: View {
    var onRetry: () -> Void = {}
    @EnvironmentObject private var settings: SettingsStore
    @ObservedObject private var offline = OfflineStore.shared

    private let sorts = ["Популярное", "Новинки", "Рейтинг", "Обновления"]
    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                offlineBanner
                sortChips
                SectionTitle(text: "Популярное")
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(offline.downloadedReleases) { release in
                        NavigationLink {
                            OfflineReleaseView(release: release)
                        } label: {
                            OfflinePosterTile(release: release)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .animation(settings.animation, value: offline.downloadedReleases.count)
            }
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
    }

    private var offlineBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "airplane.circle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(settings.theme.accent)
            Text("Офлайн-режим · скачано: \(offline.downloadedReleases.count)")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
            Spacer(minLength: 8)
            Button {
                onRetry()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Обновить")
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }

    private var sortChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(sorts.enumerated()), id: \.offset) { index, title in
                    Text(title)
                        .font(.system(size: 13, weight: index == 0 ? .semibold : .regular))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(
                            index == 0
                                ? AnyShapeStyle(LinearGradient(colors: [settings.theme.accent, settings.theme.accent2],
                                                               startPoint: .topLeading, endPoint: .bottomTrailing))
                                : AnyShapeStyle(Color.white.opacity(0.09)),
                            in: Capsule()
                        )
                        .overlay(Capsule().strokeBorder(Color.white.opacity(index == 0 ? 0.25 : 0.10), lineWidth: 1))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
        }
    }
}

/// Карточка скачанного релиза в сетке, как обычный PosterTile.
struct OfflinePosterTile: View {
    let release: OfflineRelease
    @EnvironmentObject private var settings: SettingsStore
    @ObservedObject private var offline = OfflineStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                OfflinePoster(url: offline.posterURL(for: release, width: 300), cornerRadius: CGFloat(settings.cardCorner))
                    .aspectRatio(2.0 / 3.0, contentMode: .fit)
                if settings.showRatings, let grade = release.grade, grade > 0 {
                    HStack(spacing: 2) {
                        Image(systemName: "star.fill").font(.system(size: 9))
                        Text(String(format: "%.1f", grade)).font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .glassCapsule(tint: nil, interactive: false)
                    .padding(6)
                }
            }
            Text(release.title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
    }
}

/// Карточка скачанного аниме без интернета в обычном оформлении Aninami:
/// постер, рейтинг, жанры, описание, факты и серии из памяти.
struct OfflineReleaseView: View {
    let release: OfflineRelease

    @EnvironmentObject private var settings: SettingsStore
    @ObservedObject private var offline = OfflineStore.shared
    @State private var playerRoute: PlayerRoute?
    @State private var descriptionExpanded = false

    private var episodes: [OfflineItem] {
        offline.downloadedEpisodes(releaseID: release.releaseID)
    }

    private var genres: [String] {
        (release.genres ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    var body: some View {
        ZStack {
            ThemeBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if !genres.isEmpty { genreRow }
                    descriptionBlock
                    factsBlock
                    episodesBlock
                    offlineNote
                }
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .fullScreenCover(item: $playerRoute) { route in
            PlayerView(route: route)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            OfflinePoster(url: offline.posterURL(for: release, width: 500), cornerRadius: CGFloat(settings.cardCorner))
                .frame(width: 130, height: 190)
            VStack(alignment: .leading, spacing: 6) {
                Text(release.title)
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                if let original = release.originalTitle, !original.isEmpty {
                    Text(original)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(2)
                }
                HStack(spacing: 8) {
                    if let grade = release.grade, grade > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "star.fill").font(.system(size: 10))
                            Text(String(format: "%.1f", grade)).font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(settings.theme.accent)
                    }
                    if let year = release.year, !year.isEmpty {
                        Text(year)
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    if let status = release.statusName, !status.isEmpty {
                        Text(status)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.7))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.white.opacity(0.08), in: Capsule())
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.circle.fill").font(.system(size: 12))
                    Text("Скачано серий: \(offline.downloadedCount(releaseID: release.releaseID))")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(settings.theme.accent)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
    }

    private var genreRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(genres, id: \.self) { genre in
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

    @ViewBuilder
    private var descriptionBlock: some View {
        let text = release.description ?? ""
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(text)
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.88))
                    .lineLimit(descriptionExpanded ? nil : 5)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
                Button(descriptionExpanded ? "Свернуть" : "Читать далее") {
                    withAnimation(.easeInOut(duration: 0.2)) { descriptionExpanded.toggle() }
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(settings.theme.accent)
                .padding(.horizontal, 16)
            }
        }
    }

    private var factsBlock: some View {
        let rows: [(String, String?)] = [
            ("Тип", release.categoryName),
            ("Год", release.year),
            ("Серии", release.episodesTotal.map { "\($0)" }),
            ("Длительность", release.duration.map { "\($0) мин." }),
            ("Статус", release.statusName),
            ("Страна", release.country),
            ("Студия", release.studio),
            ("Режиссёр", release.director),
            ("Автор", release.author),
            ("Выход", release.releaseDate),
            ("Возраст", release.ageText)
        ].filter { ($0.1 ?? "").isEmpty == false }
        return Group {
            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(text: "Информация")
                    GlassCard(cornerRadius: CGFloat(settings.cardCorner)) {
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
            }
        }
    }

    private var episodesBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle(text: "Серии")
            ForEach(groupedKeys, id: \.self) { key in
                let list = grouped[key] ?? []
                if let first = list.first {
                    Text(groupTitle(first))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.65))
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .padding(.bottom, 4)
                    ForEach(list) { item in
                        Button {
                            play(item, group: list)
                        } label: {
                            HStack(spacing: 10) {
                                Text(offlineEpisodeTitle(position: item.position, name: item.title))
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: 14))
                                    .foregroundStyle(settings.theme.accent.opacity(0.85))
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider()
                            .overlay(Color.white.opacity(0.07))
                            .padding(.leading, 16)
                    }
                }
            }
        }
    }

    private var offlineNote: some View {
        HStack(spacing: 8) {
            Image(systemName: "airplane.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(settings.theme.accent)
            Text("Скачанные серии играют без интернета.")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.55))
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    private var grouped: [String: [OfflineItem]] {
        Dictionary(grouping: episodes, by: { "\($0.typeID)-\($0.sourceID)" })
    }

    private var groupedKeys: [String] {
        grouped.keys.sorted { (grouped[$0]?.first?.typeName ?? "") < (grouped[$1]?.first?.typeName ?? "") }
    }

    private func groupTitle(_ item: OfflineItem) -> String {
        "\(item.typeName) · \(item.sourceName)"
    }

    private func play(_ item: OfflineItem, group: [OfflineItem]) {
        guard let first = group.first else { return }
        let type = ReleaseType(
            id: first.typeID, name: first.typeName, icon: nil, isSub: first.typeIsSubtitles,
            episodesCount: group.count, viewCount: nil, workers: nil, pinned: nil, quality: nil
        )
        let source = ReleaseSource(
            id: first.sourceID, name: first.sourceName,
            episodesCount: group.count, quality: nil, isViewed: nil, pinned: nil
        )
        let list = group.sorted { $0.position < $1.position }.map {
            ReleaseEpisode(position: $0.position, name: $0.title, url: nil, iframe: nil, quality: nil, isWatched: nil, playbackPosition: nil)
        }
        playerRoute = PlayerRoute(
            release: offline.makeRelease(release), type: type, source: source,
            episodes: list, startPosition: item.position
        )
    }
}
