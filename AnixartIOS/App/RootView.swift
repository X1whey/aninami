import SwiftUI

/// Корень приложения: нижняя панель как в Anixart —
/// четыре вкладки в стеклянной капсуле и кнопка поиска справа от них, в один ряд.
/// Профиль открывается аватаром в правом верхнем углу шапки.
struct RootView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var settings: SettingsStore
    @State private var selection: AppTab = .home
    @State private var searchPresented = false

    enum AppTab: String, CaseIterable, Hashable {
        case home, discover, bookmarks, feed

        var title: String {
            switch self {
            case .home: return "Главная"
            case .discover: return "Обзор"
            case .bookmarks: return "Закладки"
            case .feed: return "Лента"
            }
        }

        var icon: String {
            switch self {
            case .home: return "house.fill"
            case .discover: return "square.grid.2x2.fill"
            case .bookmarks: return "bookmark.fill"
            case .feed: return "newspaper.fill"
            }
        }
    }

    var body: some View {
        ZStack {
            TabView(selection: $selection) {
                NavigationStack {
                    HomeView().appDestinations()
                        .bottomBarInset()
                        .toolbar(.hidden, for: .tabBar)
                }
                .tag(AppTab.home)

                NavigationStack {
                    DiscoverView().appDestinations()
                        .bottomBarInset()
                        .toolbar(.hidden, for: .tabBar)
                }
                .tag(AppTab.discover)

                NavigationStack {
                    BookmarksView().appDestinations()
                        .bottomBarInset()
                        .toolbar(.hidden, for: .tabBar)
                }
                .tag(AppTab.bookmarks)

                NavigationStack {
                    FeedView().appDestinations()
                        .bottomBarInset()
                        .toolbar(.hidden, for: .tabBar)
                }
                .tag(AppTab.feed)
            }
            .tint(settings.theme.accent)

            bottomBar
        }
        .sensoryFeedback(.selection, trigger: selection)
        .fullScreenCover(isPresented: $searchPresented) {
            NavigationStack {
                SearchView(onClose: { searchPresented = false })
                    .appDestinations()
            }
            .environmentObject(session)
            .environmentObject(settings)
            .preferredColorScheme(.dark)
            .tint(settings.theme.accent)
        }
    }

    // MARK: - Нижняя панель: 4 вкладки + поиск справа

    private var bottomBar: some View {
        VStack {
            Spacer()
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    ForEach(AppTab.allCases, id: \.self) { tab in
                        Button {
                            selection = tab
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: tab.icon)
                                    .font(.system(size: 18, weight: .semibold))
                                    .frame(height: 22)
                                Text(tab.title)
                                    .font(.system(size: 10, weight: selection == tab ? .semibold : .regular))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            .foregroundStyle(selection == tab ? settings.theme.accent : Color.white.opacity(0.6))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .animation(settings.animation, value: selection)
                        .accessibilityLabel(tab.title)
                    }
                }
                .padding(.horizontal, 6)
                .glassSurface(cornerRadius: 28, interactive: false)

                Button {
                    searchPresented = true
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 54, height: 54)
                        .glassSurface(cornerRadius: 27, tint: settings.theme.accent.opacity(0.35), interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Поиск")
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
        }
    }
}

// MARK: - Навигация по релизам и коллекциям

extension View {
    /// Отступ прокрутки под нижнюю панель, чтобы контент не уходил под неё.
    func bottomBarInset() -> some View {
        self.safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: 72)
        }
    }
}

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
