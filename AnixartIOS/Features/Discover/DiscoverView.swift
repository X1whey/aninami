import SwiftUI

/// Вкладка «Обзор» как в Anixart: шапка с логотипом и кнопками, большие баннеры,
/// ряд плиток-разделов и лента блоков (рекомендации, смотрят сейчас, обсуждают,
/// коллекции недели, комментарии недели).
struct DiscoverView: View {
    @EnvironmentObject private var settings: SettingsStore
    @State private var hub: DiscoverHub?
    @State private var isLoading = true
    @State private var errorText: String?

    private let api = AnixartAPI()

    var body: some View {
        ZStack {
            ThemeBackground()
            GeometryReader { geo in
                let bannerWidth = max(220, geo.size.width - 40)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        if let errorText, hub == nil {
                            LoadStateView(message: errorText) { Task { await load() } }
                        } else if isLoading && hub == nil {
                            DiscoverSkeleton(bannerWidth: bannerWidth)
                        } else if let banners = hub?.interesting, !banners.isEmpty {
                            BannerCarousel(banners: banners, cardWidth: bannerWidth)
                        }

                        QuickTiles()
                            .padding(.horizontal, 16)

                        if let hub {
                            DiscoverHubFeed(hub: hub)
                        }
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 120)
                }
                .scrollIndicators(.hidden)
                .refreshable { await load() }
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                DiscoverLogoButton()
            }
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 14) {
                    SettingsToolbarButton()
                    ProfileAvatarButton()
                }
            }
        }
        .task { if hub == nil { await load() } }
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

// MARK: - Плитки разделов

/// Пять плиток быстрых разделов: популярное, расписание, коллекции, фильтр, рандом.
struct QuickTiles: View {
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            tile(title: "Популярное", icon: "flame.fill") { PopularCatalogView() }
            tile(title: "Расписание", icon: "calendar") {
                DiscoverScreen(title: "Расписание") { ScheduleView() }
            }
            tile(title: "Коллекции", icon: "list.bullet.rectangle") {
                DiscoverScreen(title: "Коллекции") { CollectionsListView() }
            }
            tile(title: "Фильтр", icon: "slider.horizontal.3") {
                DiscoverScreen(title: "Фильтр") { FilterView() }
            }
            tile(title: "Рандом", icon: "shuffle") {
                DiscoverScreen(title: "Случайное") { RandomReleaseView() }
            }
        }
    }

    private func tile<Destination: View>(
        title: String,
        icon: String,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink(destination: destination()) {
            TileLabel(title: title, icon: icon)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }
}

private struct TileLabel: View {
    let title: String
    let icon: String
    @EnvironmentObject private var settings: SettingsStore
    @State private var pressed = false

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(settings.theme.accent)
                .frame(maxWidth: .infinity)
                .aspectRatio(1, contentMode: .fit)
                .background(
                    Color.white.opacity(0.09),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                )
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.88))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .scaleEffect(pressed ? 0.94 : 1)
        .animation(settings.animation, value: pressed)
        .onLongPressGesture(minimumDuration: 0.01, pressing: { isPressing in
            pressed = isPressing
        }, perform: {})
    }
}

// MARK: - Лента блоков (discover/hub)

/// Логотип в шапке обзора (карминное пламя, как маскот Anixart).
struct DiscoverLogoButton: View {
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        Image(systemName: "flame.fill")
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 34, height: 34)
            .background(
                LinearGradient(colors: [settings.theme.accent, settings.theme.accent2],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: Circle()
            )
            .accessibilityLabel("Aninami")
    }
}

struct DiscoverHubFeed: View {
    let hub: DiscoverHub

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let recommendations = hub.recommendations, !recommendations.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    DiscoverSectionHeader(title: "Рекомендации")
                    PosterCarousel(releases: recommendations)
                }
            }
            if let watching = hub.watching, !watching.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    DiscoverSectionHeader(title: "Смотрят сейчас") {
                        WatchingAllView()
                    }
                    PosterCarousel(releases: watching)
                }
            }
            if let discussing = hub.discussing, !discussing.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    DiscoverSectionHeader(title: "Обсуждают")
                    PosterCarousel(releases: discussing)
                }
            }
            if let collections = hub.collections, !collections.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    DiscoverSectionHeader(title: "Коллекции недели") {
                        DiscoverScreen(title: "Коллекции") { CollectionsListView() }
                    }
                    CollectionsRow(collections: Array(collections.prefix(10)))
                }
            }
            if let comments = hub.comments, !comments.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    DiscoverSectionHeader(title: "Комментарии недели")
                    CommentWeekRow(comments: comments)
                }
            }
            if hub.interesting?.isEmpty != false, hub.watching?.isEmpty != false,
               hub.discussing?.isEmpty != false, hub.collections?.isEmpty != false,
               hub.comments?.isEmpty != false {
                EmptyStateView(icon: "rectangle.on.rectangle.slash", text: "Обзор сейчас пуст.")
            }
        }
    }
}

/// Заголовок блока обзора с необязательной ссылкой «Показать все» справа.
struct DiscoverSectionHeader<Destination: View>: View {
    let title: String
    @ViewBuilder var destination: () -> Destination
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Spacer(minLength: 12)
            NavigationLink(destination: destination()) {
                Text("Показать все")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(settings.theme.accent)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
    }
}

extension DiscoverSectionHeader where Destination == EmptyView {
    init(title: String) {
        self.title = title
        self.destination = { EmptyView() }
    }
}

/// Горизонтальная карусель постеров.
struct PosterCarousel: View {
    let releases: [Release]
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(releases) { release in
                    NavigationLink(value: release) {
                        PosterTile(release: release)
                            .frame(width: 132)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
        .animation(settings.animation, value: releases.count)
    }
}

// MARK: - Скелетон загрузки

struct DiscoverSkeleton: View {
    let bannerWidth: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color.white.opacity(0.07))
                    .frame(width: bannerWidth, height: bannerWidth * 9 / 16)
                    .shimmer()
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.white.opacity(0.07))
                    .frame(width: bannerWidth * 0.6, height: 18)
                    .shimmer()
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.white.opacity(0.05))
                    .frame(width: bannerWidth * 0.8, height: 13)
                    .shimmer()
            }
            .padding(.horizontal, 20)

            HStack(spacing: 8) {
                ForEach(0..<5, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.white.opacity(0.07))
                        .aspectRatio(1, contentMode: .fit)
                        .shimmer()
                }
            }
            .padding(.horizontal, 16)

            HStack(alignment: .top, spacing: 12) {
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.white.opacity(0.07))
                        .frame(width: 132, height: 198)
                        .shimmer()
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

// MARK: - Большие баннеры

/// Карусель баннеров обзора: карточка почти во всю ширину, заголовок и описание под ней.
struct BannerCarousel: View {
    let banners: [HubBanner]
    let cardWidth: CGFloat
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(banners) { banner in
                    VStack(alignment: .leading, spacing: 10) {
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
                        .frame(width: cardWidth, height: cardWidth * 9 / 16)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: CGFloat(settings.cardCorner) + 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: CGFloat(settings.cardCorner) + 6, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                        )

                        VStack(alignment: .leading, spacing: 4) {
                            if let title = banner.title, !title.isEmpty {
                                Text(title)
                                    .font(.system(size: 19, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            if let description = banner.description, !description.isEmpty {
                                Text(description)
                                    .font(.system(size: 14))
                                    .foregroundStyle(.white.opacity(0.62))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        .frame(width: cardWidth, alignment: .leading)
                    }
                    .frame(width: cardWidth, alignment: .leading)
                }
            }
            .padding(.horizontal, 20)
        }
    }
}

// MARK: - Комментарии недели

struct CommentWeekRow: View {
    let comments: [HubComment]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(comments) { comment in
                    if let release = comment.release {
                        NavigationLink(value: release) {
                            CommentCard(comment: comment, release: release)
                        }
                        .buttonStyle(.plain)
                    } else {
                        CommentCard(comment: comment, release: nil)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

struct CommentCard: View {
    let comment: HubComment
    let release: Release?
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                avatar
                VStack(alignment: .leading, spacing: 1) {
                    Text(comment.authorName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let date = comment.date {
                        Text(date.formatted(.relative(presentation: .named)))
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }

            Text(comment.message ?? "")
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.88))
                .lineLimit(4)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let release {
                HStack(spacing: 8) {
                    PosterImage(url: release.posterURL, cornerRadius: 6)
                        .frame(width: 26, height: 38)
                    Text(release.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(14)
        .frame(width: 280, alignment: .leading)
        .background(
            Color.white.opacity(0.07),
            in: RoundedRectangle(cornerRadius: CGFloat(settings.cardCorner), style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: CGFloat(settings.cardCorner), style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        )
    }

    private var avatar: some View {
        Group {
            if let url = comment.profile?.avatarProxiedURL {
                AsyncImage(url: url, transaction: Transaction(animation: .easeIn(duration: 0.2))) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                    } else {
                        avatarPlaceholder
                    }
                }
            } else {
                avatarPlaceholder
            }
        }
        .frame(width: 34, height: 34)
        .clipShape(Circle())
    }

    private var avatarPlaceholder: some View {
        Image(systemName: "person.fill")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(0.14))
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
