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

/// Главная без интернета: только скачанные аниме, с постером и инфой.
struct HomeOfflineView: View {
    var onRetry: () -> Void = {}
    @EnvironmentObject private var settings: SettingsStore
    @ObservedObject private var offline = OfflineStore.shared

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "airplane.circle.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(settings.theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Офлайн-режим")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                        Text("Нет интернета. Доступны скачанные аниме.")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    Spacer(minLength: 8)
                    Button {
                        onRetry()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Обновить")
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)

                ForEach(offline.downloadedReleases) { release in
                    NavigationLink {
                        OfflineReleaseView(release: release)
                    } label: {
                        offlineRow(release)
                    }
                    .buttonStyle(.plain)
                    Divider()
                        .overlay(Color.white.opacity(0.07))
                        .padding(.leading, 112)
                }
            }
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
    }

    private func offlineRow(_ release: OfflineRelease) -> some View {
        HStack(alignment: .top, spacing: 12) {
            OfflinePoster(url: offline.posterURL(for: release, width: 300), cornerRadius: CGFloat(settings.cardCorner))
                .frame(width: 84, height: 120)
            VStack(alignment: .leading, spacing: 4) {
                Text(release.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                if let original = release.originalTitle {
                    Text(original)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }
                Text(subtitle(release))
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(2)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 12))
                    Text("Скачано серий: \(offline.downloadedCount(releaseID: release.releaseID))")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(settings.theme.accent)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private func subtitle(_ release: OfflineRelease) -> String {
        var parts: [String] = []
        if let year = release.year, !year.isEmpty { parts.append(year) }
        if let grade = release.grade, grade > 0 { parts.append(String(format: "%.1f", grade)) }
        if let genres = release.genres, !genres.isEmpty { parts.append(genres) }
        return parts.joined(separator: " · ")
    }
}

/// Карточка скачанного аниме без интернета: постер, инфа и список серий из памяти.
struct OfflineReleaseView: View {
    let release: OfflineRelease

    @EnvironmentObject private var settings: SettingsStore
    @ObservedObject private var offline = OfflineStore.shared
    @State private var playerRoute: PlayerRoute?

    private var episodes: [OfflineItem] {
        offline.downloadedEpisodes(releaseID: release.releaseID)
    }

    var body: some View {
        ZStack {
            ThemeBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if let text = release.description, !text.isEmpty {
                        Text(text)
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.88))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 16)
                    }
                    facts
                    episodesBlock
                }
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $playerRoute) { route in
            PlayerView(route: route)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            OfflinePoster(url: offline.posterURL(for: release, width: 400), cornerRadius: CGFloat(settings.cardCorner))
                .frame(width: 120, height: 172)
            VStack(alignment: .leading, spacing: 6) {
                Text(release.title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                if let original = release.originalTitle {
                    Text(original)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.6))
                }
                if let year = release.year, !year.isEmpty {
                    Text(year)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.7))
                }
                if let grade = release.grade, grade > 0 {
                    Text(String(format: "Рейтинг %.1f", grade))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(settings.theme.accent)
                }
                if let genres = release.genres, !genres.isEmpty {
                    Text(genres)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(3)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
    }

    private var facts: some View {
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

    private var episodesBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle(text: "Скачанные серии")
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
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 20))
                                    .foregroundStyle(settings.theme.accent)
                                Text(item.title)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(.white)
                                Spacer(minLength: 0)
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.white.opacity(0.45))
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
