import SwiftUI

/// Вкладка «Обзор» как в Anixart: большие баннеры с автопрокруткой, плитки разделов
/// и лента блоков (смотрят сейчас, обсуждают, коллекции и комментарии недели).
struct DiscoverView: View {
    @EnvironmentObject private var settings: SettingsStore
    @State private var hub: DiscoverHub?
    @State private var weekly: [AniCollection] = []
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
                            BannerCarousel(banners: banners, screenWidth: geo.size.width)
                        }

                        QuickTiles()
                            .padding(.horizontal, 16)

                        if let hub {
                            DiscoverHubFeed(hub: hub, weeklyCollections: weekly)
                                .transition(.opacity)
                        }
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 120)
                    .background(ScrollOffsetReader())
                }
                .coordinateSpace(name: "discoverScroll")
                .onPreferenceChange(ScrollOffsetKey.self) { zone in
                    handlePull(zone)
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

    // MARK: - Загрузка

    /// Слежение за подтягиванием: сюда приходит не точный сдвиг, а зона
    /// (0 — у верха, 55 — между порогами, 100 — пора обновлять), поэтому
    /// вёрстка не дёргается на каждый кадр прокрутки.
    private func handlePull(_ zone: CGFloat) {
        if zone < 55 { pullArmed = true }
        guard zone >= 100, pullArmed, !isRefreshing, !isLoading, hub != nil else { return }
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
            }
        } catch {
            errorText = error.localizedDescription
        }
        withAnimation(.smooth(duration: 0.25)) { isRefreshing = false }
    }
}

// MARK: - Свой pull-to-refresh без системного спиннера

private struct ScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Передаёт не точный сдвиг, а зону: 0 — у верха, 55 — между 10 и 70 pt,
/// 100 — подтянуто больше 70 pt. Preference меняется только на границах,
/// и SwiftUI не перерисовывает ленту каждый кадр прокрутки.
private struct ScrollOffsetReader: View {
    var body: some View {
        GeometryReader { geo in
            let minY = geo.frame(in: .named("discoverScroll")).minY
            let zone: CGFloat = minY < 10 ? 0 : (minY > 70 ? 100 : 55)
            Color.clear.preference(key: ScrollOffsetKey.self, value: zone)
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
