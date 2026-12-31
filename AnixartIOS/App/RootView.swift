import SwiftUI

struct RootView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        TabView {
            NavigationStack {
                HomeView()
            }
            .tabItem { Label("Главная", systemImage: "sparkles") }

            NavigationStack {
                SearchView()
            }
            .tabItem { Label("Поиск", systemImage: "magnifyingglass") }

            NavigationStack {
                LibraryView()
            }
            .tabItem { Label("Библиотека", systemImage: "bookmark.fill") }

            NavigationStack {
                ProfileView()
            }
            .tabItem { Label("Профиль", systemImage: "person.fill") }
        }
        .tint(settings.theme.accent)
    }
}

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
