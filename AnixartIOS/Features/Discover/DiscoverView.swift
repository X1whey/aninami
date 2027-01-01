import SwiftUI

/// Вкладка «Обзор» как в Anixart: большие баннеры с автопрокруткой, плитки разделов
/// и бесконечная лента блоков (смотрят сейчас, обсуждают, коллекции и комментарии недели).
struct DiscoverView: View {
    @EnvironmentObject private var settings: SettingsStore
    @State private var hub: DiscoverHub?
    @State private var weekly: [AniCollection] = []
    @State private var extraWatching: [[Release]] = []
    @State private var watchingPage = 0
    @State private var watchingDone = false
    @State private var loadingMore = false
    @State private var isLoading = true
    @State private var isRefreshing = false
    @State private var pullArmed = true
    @State private var errorText: String?

    private let api = AnixartAPI()

    var body: some View {
        ZStack {
            ThemeBackground()
            GeometryReader { geo in
                let bannerWidth = max(220, geo.size.width - 40)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        if isRefreshing {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .tint(settings.theme.accent)
                                    .scaleEffect(0.9)
                                Text("Обновляем…")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 2)
                        }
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
                            DiscoverHubFeed(
                                hub: hub,
                                weeklyCollections: weekly,
                                extraWatching: extraWatching
                            )
                            .transition(.opacity)
                        }

                        footer
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 120)
                    .background(ScrollOffsetReader())
                }
                .coordinateSpace(name: "discoverScroll")
                .onPreferenceChange(ScrollOffsetKey.self) { minY in
                    handlePull(minY)
                }
                .scrollIndicators(.hidden)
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

    /// Низ ленты: пока есть страницы «Смотрят сейчас», догружаем их при прокрутке вниз.
    @ViewBuilder
    private var footer: some View {
        if hub != nil {
            if loadingMore {
                ProgressView()
                    .tint(settings.theme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            } else if !watchingDone {
                Color.clear
                    .frame(height: 1)
                    .onAppear { Task { await loadMoreWatching() } }
            } else {
                Text("Вы долистали до конца")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.35))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
        }
    }

    // MARK: - Загрузка

    private func handlePull(_ minY: CGFloat) {
        if minY < 10 { pullArmed = true }
        guard minY > 70, pullArmed, !isRefreshing, !isLoading, hub != nil else { return }
        pullArmed = false
        Task { await refresh() }
    }

    private func load() async {
        isLoading = true
        errorText = nil
        do {
            async let loadedHub = api.discoverHub()
            async let loadedWeekly = api.weeklyCollections()
            let hubValue = try await loadedHub
            let weeklyValue = (try? await loadedWeekly) ?? []
            withAnimation(.smooth(duration: 0.35)) {
                hub = hubValue
                weekly = weeklyValue
            }
            extraWatching = []
            watchingPage = 0
            watchingDone = false
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }

    private func refresh() async {
        withAnimation(.smooth(duration: 0.25)) { isRefreshing = true }
        errorText = nil
        do {
            async let loadedHub = api.discoverHub()
            async let loadedWeekly = api.weeklyCollections()
            let hubValue = try await loadedHub
            let weeklyValue = (try? await loadedWeekly) ?? []
            withAnimation(.smooth(duration: 0.35)) {
                hub = hubValue
                weekly = weeklyValue
                extraWatching = []
            }
            watchingPage = 0
            watchingDone = false
        } catch {
            errorText = error.localizedDescription
        }
        withAnimation(.smooth(duration: 0.25)) { isRefreshing = false }
    }

    private func loadMoreWatching() async {
        guard !loadingMore, !watchingDone, hub != nil else { return }
        loadingMore = true
        do {
            let page = try await api.watching(page: watchingPage)
            if page.isEmpty {
                watchingDone = true
            } else {
                withAnimation(.smooth(duration: 0.35)) {
                    extraWatching.append(page)
                }
                watchingPage += 1
                if page.count < 25 { watchingDone = true }
            }
        } catch {
            // Не получилось — попробуем ещё раз при следующем появлении низа ленты.
        }
        loadingMore = false
    }
}

// MARK: - Свой pull-to-refresh без системного спиннера

private struct ScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct ScrollOffsetReader: View {
    var body: some View {
        GeometryReader { geo in
            Color.clear.preference(
                key: ScrollOffsetKey.self,
                value: geo.frame(in: .named("discoverScroll")).minY
            )
        }
    }
}

// MARK: - Плитки разделов

/// Пять плиток-капсул Anixart 11.3: два ряда по две, и «Рандом» по центру третьего ряда.
struct QuickTiles: View {
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                tile(title: "Популярное", icon: "flame.fill", color: Color(hex: 0xFF7A3D)) {
                    PopularCatalogView()
                }
                tile(title: "Расписание", icon: "calendar", color: Color(hex: 0x4D9BFF)) {
                    DiscoverScreen(title: "Расписание") { ScheduleView() }
                }
            }
            HStack(spacing: 10) {
                tile(title: "Коллекции", icon: "list.bullet.rectangle", color: Color(hex: 0xB77CFF)) {
                    DiscoverScreen(title: "Коллекции") { CollectionsListView() }
                }
                tile(title: "Фильтр", icon: "slider.horizontal.3", color: Color(hex: 0x35C7BF)) {
                    DiscoverScreen(title: "Фильтр") { FilterView() }
                }
            }
            GeometryReader { geo in
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    tile(title: "Рандом", icon: "shuffle", color: Color(hex: 0x57C777)) {
                        DiscoverScreen(title: "Случайное") { RandomReleaseView() }
                    }
                    .frame(width: max(0, (geo.size.width - 10) / 2))
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 56)
        }
    }

    private func tile<Destination: View>(
        title: String,
        icon: String,
        color: Color,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink(destination: destination()) {
            TileLabel(title: title, icon: icon, color: color)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }
}

private struct TileLabel: View {
    let title: String
    let icon: String
    let color: Color
    @EnvironmentObject private var settings: SettingsStore
    @State private var pressed = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(
            color.opacity(0.18),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .scaleEffect(pressed ? 0.96 : 1)
        .animation(settings.animation, value: pressed)
        .onLongPressGesture(minimumDuration: 0.01, pressing: { isPressing in
            pressed = isPressing
        }, perform: {})
    }
}

// MARK: - Логотип в шапке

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
