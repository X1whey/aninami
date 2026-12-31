import SwiftUI

/// Вкладка «Обзор» как в Anixart: популярное, расписание, коллекции, фильтр и случайный релиз.
struct DiscoverView: View {
    enum Mode: String, CaseIterable, Hashable {
        case popular = "Популярное"
        case schedule = "Расписание"
        case collections = "Коллекции"
        case filter = "Фильтр"
        case random = "Случайное"
    }

    @EnvironmentObject private var settings: SettingsStore
    @State private var mode: Mode = .popular

    var body: some View {
        ZStack {
            ThemeBackground()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ChipBar(items: Mode.allCases, selection: $mode, title: { $0.rawValue })
                        .padding(.top, 4)

                    switch mode {
                    case .popular:
                        DiscoverPopularView()
                    case .schedule:
                        ScheduleView()
                    case .collections:
                        CollectionsListView()
                    case .filter:
                        FilterView()
                    case .random:
                        RandomReleaseView()
                    }
                }
                .padding(.bottom, 120)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Обзор")
        .navigationBarTitleDisplayMode(.large)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ProfileAvatarButton()
            }
        }
    }
}

// MARK: - Популярное (discover/hub)

struct DiscoverPopularView: View {
    @EnvironmentObject private var settings: SettingsStore
    @State private var hub: DiscoverHub?
    @State private var isLoading = true
    @State private var errorText: String?

    private let api = AnixartAPI()

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 14) {
            if let errorText {
                LoadStateView(message: errorText) { Task { await load() } }
            } else if isLoading && hub == nil {
                DiscoverSkeleton()
            } else if let hub {
                if let banners = hub.interesting, !banners.isEmpty {
                    BannerCarousel(banners: banners)
                }
                if let watching = hub.watching, !watching.isEmpty {
                    SectionTitle(text: "Смотрят сейчас")
                    PosterGrid(releases: watching)
                }
                if let discussing = hub.discussing, !discussing.isEmpty {
                    SectionTitle(text: "Обсуждают")
                    PosterGrid(releases: discussing)
                }
                if let collections = hub.collections, !collections.isEmpty {
                    SectionTitle(text: "Популярные коллекции")
                    CollectionsRow(collections: Array(collections.prefix(10)))
                }
                if hub.interesting?.isEmpty != false, hub.watching?.isEmpty != false,
                   hub.collections?.isEmpty != false {
                    EmptyStateView(icon: "rectangle.on.rectangle.slash", text: "Обзор сейчас пуст.")
                }
            }
        }
        .task { if hub == nil { await load() } }
        .refreshable { await load() }
    }

    private func load() async {
        isLoading = true
        errorText = nil
        do {
            hub = try await api.discoverHub()
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }
}

struct DiscoverSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.white.opacity(0.07))
                .frame(height: 180)
                .shimmer()
                .padding(.horizontal, 16)
            HStack(spacing: 12) {
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.white.opacity(0.07))
                        .aspectRatio(2.0 / 3.0, contentMode: .fit)
                        .shimmer()
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

/// Лента-карусель баннеров обзора.
struct BannerCarousel: View {
    let banners: [HubBanner]
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(banners) { banner in
                    ZStack(alignment: .bottomLeading) {
                        Group {
                            if let url = banner.imageURL {
                                AsyncImage(url: url, transaction: Transaction(animation: .easeIn(duration: 0.25))) { phase in
                                    if case .success(let image) = phase {
                                        image.resizable().scaledToFill()
                                    } else {
                                        Color.white.opacity(0.06)
                                    }
                                }
                            } else {
                                Color.white.opacity(0.06)
                            }
                        }
                        .frame(width: 280, height: 160)
                        .clipped()

                        LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
                            .frame(width: 280, height: 160)

                        VStack(alignment: .leading, spacing: 3) {
                            if let title = banner.title, !title.isEmpty {
                                Text(title)
                                    .font(.system(size: 15, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                            }
                            if let description = banner.description, !description.isEmpty {
                                Text(description)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.75))
                                    .lineLimit(2)
                            }
                        }
                        .padding(12)
                    }
                    .frame(width: 280, height: 160)
                    .clipShape(RoundedRectangle(cornerRadius: CGFloat(settings.cardCorner) + 4, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: CGFloat(settings.cardCorner) + 4, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                    )
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

// MARK: - Горизонтальная лента коллекций

struct CollectionsRow: View {
    let collections: [AniCollection]
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(collections) { collection in
                    NavigationLink(value: collection) {
                        CollectionCard(collection: collection, width: 150)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

struct CollectionCard: View {
    let collection: AniCollection
    var width: CGFloat? = nil
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                PosterImage(url: collection.coverURL, cornerRadius: CGFloat(settings.cardCorner))
                    .aspectRatio(1.6, contentMode: .fit)
                if collection.releasesCount > 0 {
                    Text("\(collection.releasesCount)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .glassCapsule(tint: nil, interactive: false)
                        .padding(6)
                }
            }
            Text(collection.displayTitle)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if let author = collection.creator?.displayName {
                Text(author)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
        }
        .frame(width: width, alignment: .leading)
    }
}
