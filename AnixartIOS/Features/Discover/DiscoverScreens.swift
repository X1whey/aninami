import SwiftUI

/// Экран-раздел обзора: фон темы, прокрутка и заголовок.
struct DiscoverScreen<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack {
            ThemeBackground()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    content()
                }
                .padding(.top, 4)
                .padding(.bottom, 120)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
    }
}

/// Полный список «Смотрят сейчас» (POST discover/watching/{page}).
struct WatchingAllView: View {
    @EnvironmentObject private var settings: SettingsStore
    @State private var releases: [Release] = []
    @State private var page = 0
    @State private var isLoading = false
    @State private var hasMore = true
    @State private var errorText: String?

    private let api = AnixartAPI()

    var body: some View {
        ZStack {
            ThemeBackground()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if let errorText, releases.isEmpty {
                        LoadStateView(message: errorText) { Task { await reload() } }
                    } else if isLoading && releases.isEmpty {
                        ProgressView()
                            .tint(settings.theme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 50)
                    } else if releases.isEmpty {
                        EmptyStateView(icon: "play.rectangle", text: "Сейчас ничего не смотрят.")
                    } else {
                        PosterGrid(releases: releases)
                        if isLoading {
                            ProgressView()
                                .tint(settings.theme.accent)
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity)
                        } else if hasMore {
                            Button("Показать ещё") { Task { await loadNextPage() } }
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 11)
                                .glassCapsule(interactive: true)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 4)
                        }
                    }
                }
                .padding(.bottom, 120)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Смотрят сейчас")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task { if releases.isEmpty { await reload() } }
    }

    private func reload() async {
        page = 0
        hasMore = true
        errorText = nil
        releases = []
        await loadNextPage()
    }

    private func loadNextPage() async {
        guard !isLoading else { return }
        isLoading = true
        errorText = nil
        do {
            let items = try await api.watching(page: page)
            let known = Set(releases.map(\.id))
            releases.append(contentsOf: items.filter { !known.contains($0.id) })
            hasMore = !items.isEmpty
            page += 1
        } catch {
            errorText = error.localizedDescription
            hasMore = false
        }
        isLoading = false
    }
}

/// Плитка «Популярное»: каталог с сортировкой по популярности (POST filter/{page}, sort 1).
struct PopularCatalogView: View {
    @EnvironmentObject private var settings: SettingsStore
    @State private var releases: [Release] = []
    @State private var page = 0
    @State private var isLoading = false
    @State private var hasMore = true
    @State private var errorText: String?

    private let api = AnixartAPI()

    var body: some View {
        ZStack {
            ThemeBackground()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if let errorText, releases.isEmpty {
                        LoadStateView(message: errorText) { Task { await reload() } }
                    } else if isLoading && releases.isEmpty {
                        ProgressView()
                            .tint(settings.theme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 50)
                    } else if releases.isEmpty {
                        EmptyStateView(icon: "flame", text: "Каталог сейчас пуст.")
                    } else {
                        PosterGrid(releases: releases)
                        if isLoading {
                            ProgressView()
                                .tint(settings.theme.accent)
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity)
                        } else if hasMore {
                            Button("Показать ещё") { Task { await loadNextPage() } }
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 11)
                                .glassCapsule(interactive: true)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 4)
                        }
                    }
                }
                .padding(.bottom, 120)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Популярное")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task { if releases.isEmpty { await reload() } }
    }

    private func reload() async {
        page = 0
        hasMore = true
        errorText = nil
        releases = []
        await loadNextPage()
    }

    private func loadNextPage() async {
        guard !isLoading else { return }
        isLoading = true
        errorText = nil
        do {
            let items = try await api.catalog(page: page, sort: 1)
            let known = Set(releases.map(\.id))
            releases.append(contentsOf: items.filter { !known.contains($0.id) })
            hasMore = !items.isEmpty
            page += 1
        } catch {
            errorText = error.localizedDescription
            hasMore = false
        }
        isLoading = false
    }
}
