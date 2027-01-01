import SwiftUI

// MARK: - Лента блоков обзора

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
                    CommentWeekList(comments: comments)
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

            HStack(spacing: 10) {
                ForEach(0..<4, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(Color.white.opacity(0.07))
                        .frame(height: 56)
                        .frame(maxWidth: .infinity)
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

/// Карусель баннеров обзора как в Anixart: карточка 16:9 почти во всю ширину,
/// заголовок и описание под ней, без обводки.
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
                        .clipShape(RoundedRectangle(cornerRadius: CGFloat(settings.cardCorner) + 4, style: .continuous))

                        VStack(alignment: .leading, spacing: 4) {
                            if let title = banner.title, !title.isEmpty {
                                Text(title)
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            if let description = banner.description, !description.isEmpty {
                                Text(description)
                                    .font(.system(size: 15))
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

/// Комментарии недели: удобные карточки во всю ширину, сначала 4, остальные по кнопке.
struct CommentWeekList: View {
    let comments: [HubComment]
    @State private var showAll = false

    private var visible: [HubComment] {
        showAll ? comments : Array(comments.prefix(3))
    }

    var body: some View {
        VStack(spacing: 10) {
            ForEach(visible) { comment in
                if let release = comment.release {
                    NavigationLink(value: release) {
                        CommentCard(comment: comment, release: release)
                    }
                    .buttonStyle(.plain)
                } else {
                    CommentCard(comment: comment, release: nil)
                }
            }
            if comments.count > 3 {
                Button {
                    withAnimation(.smooth(duration: 0.3)) { showAll.toggle() }
                } label: {
                    Text(showAll ? "Свернуть" : "Показать все (\(comments.count))")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(hex: 0xF04E5C))
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
    }
}

struct CommentCard: View {
    let comment: HubComment
    let release: Release?
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Avatar(url: comment.profile?.avatarProxiedURL, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(comment.authorName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let date = comment.date {
                        Text(date.formatted(.relative(presentation: .named)))
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if let votes = comment.voteCount, votes > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "hand.thumbsup")
                            .font(.system(size: 11))
                        Text("\(votes)")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.white.opacity(0.5))
                }
            }

            Text(comment.isDeleted == true ? "Комментарий удалён" : (comment.message ?? ""))
                .font(.system(size: 15))
                .foregroundStyle(.white.opacity(comment.isDeleted == true ? 0.45 : 0.9))
                .lineLimit(6)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let release {
                HStack(spacing: 10) {
                    PosterImage(url: release.posterURL, cornerRadius: 8)
                        .frame(width: 34, height: 50)
                    Text(release.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.35))
                }
                .padding(8)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.white.opacity(0.07),
            in: RoundedRectangle(cornerRadius: CGFloat(settings.cardCorner), style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: CGFloat(settings.cardCorner), style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        )
    }
}

// MARK: - Горизонтальная лента коллекций

struct CollectionsRow: View {
    let collections: [AniCollection]
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(collections) { collection in
                    NavigationLink(value: collection) {
                        CollectionCard(collection: collection, width: 160)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

/// Карточка коллекции: обложка 16:10, число релизов на обложке, название и автор.
/// Если ширина не задана, тянется по родителю (сетка коллекций).
struct CollectionCard: View {
    let collection: AniCollection
    var width: CGFloat? = nil
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack(alignment: .bottomLeading) {
                Color.clear
                    .aspectRatio(1.6, contentMode: .fit)
                    .overlay(
                        PosterImage(url: collection.coverURL, cornerRadius: 16)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                if collection.releasesCount > 0 {
                    Text("\(collection.releasesCount) \(Self.releasesWord(collection.releasesCount))")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.55), in: Capsule())
                        .padding(8)
                }
            }
            Text(collection.displayTitle)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let author = collection.creator?.displayName {
                Text(author)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
        }
        .frame(width: width, alignment: .leading)
        .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
    }

    static func releasesWord(_ count: Int) -> String {
        let mod10 = count % 10, mod100 = count % 100
        if mod10 == 1 && mod100 != 11 { return "релиз" }
        if (2...4).contains(mod10) && !(12...14).contains(mod100) { return "релиза" }
        return "релизов"
    }
}
