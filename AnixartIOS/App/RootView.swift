import SwiftUI

/// Корень приложения: системная панель вкладок Apple (Liquid Glass) —
/// Главная, Обзор, Закладки, Лента. На iOS 26 поиск — системная вкладка-лупа справа от панели.
/// Профиль открывается аватаром в правом верхнем углу шапки.
struct RootView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var settings: SettingsStore
    @State private var selection: AppTab = .home
    @State private var searchQuery = ""

    enum AppTab: Hashable {
        case home, discover, bookmarks, feed, search
    }

    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                modernTabs
            } else {
                legacyTabs
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    /// iOS 26+: системная вкладка поиска (лупа справа от панели), как в Telegram.
    @available(iOS 26.0, *)
    private var modernTabs: some View {
        TabView(selection: $selection) {
            Tab("Главная", systemImage: "house.fill", value: AppTab.home) {
                NavigationStack { HomeView().appDestinations() }
            }
            Tab("Обзор", systemImage: "square.grid.2x2.fill", value: AppTab.discover) {
                NavigationStack { DiscoverView().appDestinations() }
            }
            Tab("Закладки", systemImage: "bookmark.fill", value: AppTab.bookmarks) {
                NavigationStack { BookmarksView().appDestinations() }
            }
            Tab("Лента", systemImage: "newspaper.fill", value: AppTab.feed) {
                NavigationStack { FeedView().appDestinations() }
            }
            Tab(value: AppTab.search, role: .search) {
                NavigationStack {
                    SearchView(query: $searchQuery, showsField: false)
                        .appDestinations()
                }
            }
        }
        .tint(settings.theme.accent)
        .searchable(text: $searchQuery, prompt: "Что посмотрим?")
    }

    /// iOS 17–25: поиск обычной вкладкой.
    private var legacyTabs: some View {
        TabView(selection: $selection) {
            NavigationStack { HomeView().appDestinations() }
                .tabItem { Label("Главная", systemImage: "house.fill") }
                .tag(AppTab.home)
            NavigationStack { DiscoverView().appDestinations() }
                .tabItem { Label("Обзор", systemImage: "square.grid.2x2.fill") }
                .tag(AppTab.discover)
            NavigationStack { BookmarksView().appDestinations() }
                .tabItem { Label("Закладки", systemImage: "bookmark.fill") }
                .tag(AppTab.bookmarks)
            NavigationStack { FeedView().appDestinations() }
                .tabItem { Label("Лента", systemImage: "newspaper.fill") }
                .tag(AppTab.feed)
            NavigationStack { SearchView(query: $searchQuery).appDestinations() }
                .tabItem { Label("Поиск", systemImage: "magnifyingglass") }
                .tag(AppTab.search)
        }
        .tint(settings.theme.accent)
    }
}

// MARK: - Навигация по релизам и коллекциям

extension View {
    func appDestinations() -> some View {
        self
            .navigationDestination(for: Release.self) { release in
                ReleaseDetailView(initial: release)
            }
            .navigationDestination(for: AniCollection.self) { collection in
                CollectionDetailView(collection: collection)
            }
    }
}

// MARK: - Кнопки шапки

/// Аватар профиля в правом верхнем углу: открывает профиль (вход, регистрация, настройки аккаунта).
struct ProfileAvatarButton: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        NavigationLink {
            ProfileView()
        } label: {
            Group {
                if let url = session.profile?.avatarProxiedURL {
                    AsyncImage(url: url, transaction: Transaction(animation: .easeIn(duration: 0.2))) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFill()
                        } else {
                            placeholder
                        }
                    }
                } else {
                    placeholder
                }
            }
            .frame(width: 34, height: 34)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(settings.theme.accent.opacity(0.85), lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Профиль")
    }

    private var placeholder: some View {
        Image(systemName: "person.fill")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(0.14))
    }
}

/// Шестерёнка настроек.
struct SettingsToolbarButton: View {
    var body: some View {
        NavigationLink {
            SettingsView()
        } label: {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
        }
        .accessibilityLabel("Настройки")
    }
}

// MARK: - Общие элементы

/// Заголовок раздела в стиле Anixart.
struct SectionTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 20, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 12)
    }
}

/// Карточка релиза в сетке каталога.
struct PosterTile: View {
    let release: Release
    @EnvironmentObject private var settings: SettingsStore
    @State private var pressed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                PosterImage(url: release.posterURL, cornerRadius: CGFloat(settings.cardCorner))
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

/// Сетка постеров.
struct PosterGrid: View {
    let releases: [Release]
    @EnvironmentObject private var settings: SettingsStore

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 16) {
            ForEach(releases) { release in
                NavigationLink(value: release) {
                    PosterTile(release: release)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .animation(settings.animation, value: releases.count)
    }
}

/// Стеклянная строка/карточка.
struct GlassCard<Content: View>: View {
    var cornerRadius: CGFloat = 20
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(cornerRadius: cornerRadius)
    }
}

/// Горизонтальные стеклянные чипы разделов (как суперменю в Anixart).
struct ChipBar<Item: Hashable>: View {
    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items, id: \.self) { item in
                    Button {
                        selection = item
                    } label: {
                        Text(title(item))
                            .font(.system(size: 13, weight: selection == item ? .semibold : .regular))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(
                                selection == item
                                    ? AnyShapeStyle(LinearGradient(colors: [settings.theme.accent, settings.theme.accent2],
                                                                   startPoint: .topLeading, endPoint: .bottomTrailing))
                                    : AnyShapeStyle(Color.white.opacity(0.09)),
                                in: Capsule()
                            )
                            .overlay(Capsule().strokeBorder(Color.white.opacity(selection == item ? 0.25 : 0.10), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .animation(settings.animation, value: selection)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
    }
}

/// Общие состояния экранов каталога.
struct LoadStateView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 30))
                .foregroundStyle(.white.opacity(0.45))
            Text(message)
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
            Button("Повторить", action: retry)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .glassCapsule(interactive: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .padding(.horizontal, 24)
    }
}

/// Пустое состояние с иконкой и подсказкой.
struct EmptyStateView: View {
    let icon: String
    let text: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 32))
                .foregroundStyle(.white.opacity(0.35))
            Text(text)
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.65))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 56)
        .padding(.horizontal, 24)
    }
}
