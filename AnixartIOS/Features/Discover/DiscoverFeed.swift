import SwiftUI

// MARK: - Лента блоков обзора

struct DiscoverHubFeed: View {
    let hub: DiscoverHub
    let weeklyCollections: [AniCollection]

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
                    DiscoverSectionHeader(title: "Обсуждают") {
                        DiscussingAllView(releases: discussing)
                    }
                    PosterCarousel(releases: discussing)
                }
            }
            if !weeklyCollections.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    DiscoverSectionHeader(title: "Коллекции недели") {
                        DiscoverScreen(title: "Коллекции недели") { WeeklyCollectionsView() }
                    }
                    CollectionsRow(collections: Array(weeklyCollections.prefix(10)))
                }
            }
            if let comments = hub.comments, !comments.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    DiscoverSectionHeader(title: "Комментарии недели")
                    CommentWeekList(comments: comments)
                }
            }
            if hub.interesting?.isEmpty != false, hub.watching?.isEmpty != false,
               hub.discussing?.isEmpty != false, weeklyCollections.isEmpty,
               hub.comments?.isEmpty != false {
                EmptyStateView(icon: "rectangle.on.rectangle.slash", text: "Обзор сейчас пуст.")
            }
        }
    }
}

/// Все релизы блока «Обсуждают» (в hub их до 5, отдельной страницы в API нет).
struct DiscussingAllView: View {
    let releases: [Release]
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        ZStack {
            ThemeBackground()
            ScrollView {
                if releases.isEmpty {
                    EmptyStateView(icon: "bubble.left.and.bubble.right", text: "Сейчас ничего не обсуждают.")
                } else {
                    PosterGrid(releases: releases)
                        .padding(.top, 8)
                }
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Обсуждают")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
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

/// Горизонтальная карусель постеров (ленивая: грузит только видимые плитки).
struct PosterCarousel: View {
    let releases: [Release]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(releases) { release in
                    NavigationLink(value: release) {
                        CarouselPosterTile(release: release)
                            .frame(width: 132)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

/// Маленькая плитка карусели: постер просит у прокси шириной 400 px, а не 1000.
struct CarouselPosterTile: View {
    let release: Release
    @EnvironmentObject private var settings: SettingsStore
    @State private var pressed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                PosterImage(url: release.posterURL(width: 400), cornerRadius: CGFloat(settings.cardCorner))
                    .aspectRatio(2.0 / 3.0, contentMode: .fit)
                if settings.showRatings, let rating = release.ratingText {
                    HStack(spacing: 2) {
                        Image(systemName: "star.fill").font(.system(size: 9))
                        Text(rating).font(.system(size: 11, weight: .semibold))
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
        .scaleEffect(pressed ? 0.96 : 1)
        .animation(settings.animation, value: pressed)
        .onLongPressGesture(minimumDuration: 0.01, pressing: { isPressing in
            pressed = isPressing
        }, perform: {})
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

/// Карусель баннеров как в Anixart: каждая страница во всю ширину экрана,
/// карточка 16:9 с отступами 20 по бокам, листается постранично ровно по центру.
/// Сама перелистывается каждые 8 секунд; полоска-таймер лежит на постере.
/// Тап открывает релиз из поля action.
struct BannerCarousel: View {
    let banners: [HubBanner]
    let screenWidth: CGFloat
    @State private var currentID: Int?
    @EnvironmentObject private var settings: SettingsStore

    private let slideDuration: Double = 8
    private let sideInset: CGFloat = 20

    private var cardWidth: CGFloat { max(200, screenWidth - sideInset * 2) }
    private var posterHeight: CGFloat { cardWidth * 9 / 16 }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 0) {
                ForEach(banners) { banner in
                    Group {
                        if let releaseID = banner.releaseID {
                            NavigationLink {
                                ReleaseLoaderView(releaseID: releaseID)
                            } label: {
                                bannerCard(banner)
                            }
                            .buttonStyle(.plain)
                        } else {
                            bannerCard(banner)
                        }
                    }
                    .frame(width: screenWidth, alignment: .top)
                    .id(banner.id)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $currentID)
        .onAppear {
            if currentID == nil { currentID = banners.first?.id }
        }
        .task(id: currentID) {
            await autoAdvance()
        }
    }

    private func autoAdvance() async {
        guard banners.count > 1 else { return }
        try? await Task.sleep(nanoseconds: UInt64(slideDuration * 1_000_000_000))
        if Task.isCancelled { return }
        guard let currentID, let index = banners.firstIndex(where: { $0.id == currentID }) else { return }
        let next = banners[(index + 1) % banners.count]
        withAnimation(.smooth(duration: 0.4)) { self.currentID = next.id }
    }

    private func bannerCard(_ banner: HubBanner) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Group {
                if let url = PosterURL.make(banner.image, width: 900) ?? banner.imageURL {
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
            .frame(width: cardWidth, height: posterHeight)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: CGFloat(settings.cardCorner) + 4, style: .continuous))
            .overlay(alignment: .bottom) {
                if banners.count > 1 {
                    BannerTimerBar(active: currentID == banner.id, duration: slideDuration)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 10)
                        .allowsHitTesting(false)
                }
            }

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

/// Полоска-таймер внизу постера. Лежит в самой карточке, поэтому уезжает
/// вместе с баннером при прокрутке. Анимируется только у активного баннера.
private struct BannerTimerBar: View {
    let active: Bool
    let duration: Double
    @State private var progress: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.28))
                Capsule()
                    .fill(Color.white.opacity(0.95))
                    .frame(width: geo.size.width * progress)
            }
        }
        .frame(height: 3)
        .opacity(active ? 1 : 0)
        .onAppear {
            if active { run() }
        }
        .onChange(of: active) { _, isOn in
            if isOn { run() } else { progress = 0 }
        }
    }

    private func run() {
        progress = 0
        withAnimation(.linear(duration: duration)) { progress = 1 }
    }
}

/// Открывает релиз по id (нужно для баннеров: у них есть только id).
struct ReleaseLoaderView: View {
    let releaseID: Int
    @EnvironmentObject private var settings: SettingsStore
    @State private var release: Release?
    @State private var errorText: String?

    private let api = AnixartAPI()

    var body: some View {
        Group {
            if let release {
                ReleaseDetailView(initial: release)
            } else if let errorText {
                ZStack {
                    ThemeBackground()
                    LoadStateView(message: errorText) { Task { await load() } }
                }
            } else {
                ZStack {
                    ThemeBackground()
                    ProgressView().tint(settings.theme.accent)
                }
            }
        }
        .task { if release == nil { await load() } }
    }

    private func load() async {
        errorText = nil
        do {
            release = try await api.release(id: releaseID)
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - Коллекции недели (collection/hub -> weekly)

/// Полный список коллекций недели.
struct WeeklyCollectionsView: View {
    @EnvironmentObject private var settings: SettingsStore
    @State private var collections: [AniCollection] = []
    @State private var isLoading = true
    @State private var errorText: String?

    private let api = AnixartAPI()
    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        ZStack {
            ThemeBackground()
            ScrollView {
                if isLoading && collections.isEmpty {
                    ProgressView()
                        .tint(settings.theme.accent)
                        .padding(.top, 50)
                } else if let errorText, collections.isEmpty {
                    LoadStateView(message: errorText) { Task { await load() } }
                } else if collections.isEmpty {
                    EmptyStateView(icon: "rectangle.stack", text: "Коллекций недели пока нет.")
                } else {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(collections) { collection in
                            NavigationLink(value: collection) {
                                CollectionCard(collection: collection)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 120)
                }
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Коллекции недели")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task { if collections.isEmpty { await load() } }
    }

    private func load() async {
        isLoading = true
        errorText = nil
        do {
            collections = try await api.weeklyCollections()
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }
}

// MARK: - Комментарии недели

/// Удобные карточки во всю ширину: сначала 3, остальные по кнопке.
struct CommentWeekList: View {
    let comments: [HubComment]
    @State private var showAll = false

    private var visible: [HubComment] {
        showAll ? comments : Array(comments.prefix(3))
    }

    var body: some View {
        VStack(spacing: 10) {
            ForEach(visible) { comment in
                CommentCard(comment: comment)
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
    @State private var loadedRelease: Release?
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var settings: SettingsStore
    @State private var liked = false
    @State private var voteCount = 0
    @State private var voting = false
    @State private var hint: String?
    @State private var spoilerShown = false

    private let api = AnixartAPI()

    /// В discover/hub release бывает числом (без названия и постера), тогда
    /// догружаем релиз по комментарию через release/comment/{id}.
    private var release: Release? { comment.release ?? loadedRelease }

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
                likeButton
            }

            if comment.isDeleted == true {
                Text("Комментарий удалён")
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.45))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if comment.isSpoiler == true && !spoilerShown {
                Button {
                    withAnimation(.smooth(duration: 0.2)) { spoilerShown = true }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "eye.slash")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Спойлер. Показать")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(settings.theme.accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(settings.theme.accent.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
            } else {
                Text(comment.message ?? "")
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(6)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let hint {
                Text(hint)
                    .font(.system(size: 12))
                    .foregroundStyle(settings.theme.accent)
            }

            if let release {
                NavigationLink(value: release) {
                    HStack(spacing: 10) {
                        PosterImage(url: release.posterURL(width: 200), cornerRadius: 8)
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
                .buttonStyle(.plain)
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
        .onAppear {
            if !voting {
                liked = (comment.vote ?? 0) == CommentVote.like
                voteCount = comment.voteCount ?? 0
            }
        }
        .task(id: comment.id) {
            guard comment.release == nil, loadedRelease == nil else { return }
            loadedRelease = try? await api.commentRelease(commentID: comment.id)
        }
    }

    private var likeButton: some View {
        Button {
            Task { await toggleLike() }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: liked ? "hand.thumbsup.fill" : "hand.thumbsup")
                    .font(.system(size: 12, weight: .semibold))
                Text("\(voteCount)")
                    .font(.system(size: 13, weight: .semibold))
                    .contentTransition(.numericText())
            }
            .foregroundStyle(liked ? settings.theme.accent : .white.opacity(0.55))
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(
                liked ? settings.theme.accent.opacity(0.16) : Color.white.opacity(0.07),
                in: Capsule()
            )
            .scaleEffect(voting ? 0.92 : 1)
            .animation(.smooth(duration: 0.2), value: voting)
            .animation(.smooth(duration: 0.2), value: liked)
        }
        .buttonStyle(.plain)
        .disabled(voting || comment.isDeleted == true || comment.canLike == false)
        .accessibilityLabel(liked ? "Убрать лайк" : "Лайк")
    }

    private func toggleLike() async {
        guard !voting else { return }
        hint = nil
        guard session.token != nil else {
            hint = "Войдите в аккаунт, чтобы ставить лайки."
            return
        }
        voting = true
        let wasLiked = liked
        let previousCount = voteCount
        withAnimation(.smooth(duration: 0.2)) {
            liked = !wasLiked
            voteCount = max(0, previousCount + (wasLiked ? -1 : 1))
        }
        do {
            // Снятие лайка в Anixart: сервер переключает голос, если прислать
            // тот же голос ещё раз (vote 2). Vote 0 он не принимает (code 1).
            try await api.voteComment(commentID: comment.id, vote: CommentVote.like)
        } catch {
            withAnimation(.smooth(duration: 0.2)) {
                liked = wasLiked
                voteCount = previousCount
            }
            hint = CommentVote.message(for: error)
        }
        voting = false
    }
}

// MARK: - Горизонтальная лента коллекций

struct CollectionsRow: View {
    let collections: [AniCollection]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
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
                        PosterImage(url: PosterURL.make(collection.image, width: 400) ?? collection.coverURL, cornerRadius: 16)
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
