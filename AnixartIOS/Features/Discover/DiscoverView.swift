import SwiftUI

/// Вкладка «Обзор» как в Anixart: большие баннеры, ряд плиток-разделов
/// и лента блоков (смотрят сейчас, обсуждают, популярные коллекции).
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

/// Пять плиток-капсул Anixart 11.3: две колонки, пастельный фон, цветная иконка и подпись.
struct QuickTiles: View {
    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            tile(title: "Популярное", icon: "flame.fill", color: Color(hex: 0xFF7A3D)) {
                PopularCatalogView()
            }
            tile(title: "Расписание", icon: "calendar", color: Color(hex: 0x4D9BFF)) {
                DiscoverScreen(title: "Расписание") { ScheduleView() }
            }
            tile(title: "Коллекции", icon: "list.bullet.rectangle", color: Color(hex: 0xB77CFF)) {
                DiscoverScreen(title: "Коллекции") { CollectionsListView() }
            }
            tile(title: "Фильтр", icon: "slider.horizontal.3", color: Color(hex: 0x35C7BF)) {
                DiscoverScreen(title: "Фильтр") { FilterView() }
            }
            tile(title: "Рандом", icon: "shuffle", color: Color(hex: 0x57C777)) {
                DiscoverScreen(title: "Случайное") { RandomReleaseView() }
            }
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

