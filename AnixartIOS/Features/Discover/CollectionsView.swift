import SwiftUI

/// Коллекции пользователей (GET collection/all/{page}).
struct CollectionsListView: View {
    @EnvironmentObject private var settings: SettingsStore
    @State private var collections: [AniCollection] = []
    @State private var page = 0
    @State private var isLoading = false
    @State private var hasMore = true
    @State private var errorText: String?

    private let api = AnixartAPI()
    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            if let errorText, collections.isEmpty {
                LoadStateView(message: errorText) { Task { await reload() } }
            } else if isLoading && collections.isEmpty {
                ProgressView()
                    .tint(settings.theme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 50)
            } else if collections.isEmpty {
                EmptyStateView(icon: "rectangle.stack", text: "Коллекций пока нет.")
            } else {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(collections) { collection in
                        NavigationLink(value: collection) {
                            CollectionCard(collection: collection)
                        }
                        .buttonStyle(.plain)
                        .onAppear {
                            if collection.id == collections.last?.id, hasMore, !isLoading {
                                Task { await loadNextPage() }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)

                if isLoading {
                    ProgressView().tint(settings.theme.accent).padding(.vertical, 12).frame(maxWidth: .infinity)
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
        .task { if collections.isEmpty { await reload() } }
    }

    private func reload() async {
        page = 0
        hasMore = true
        errorText = nil
        collections = []
        await loadNextPage()
    }

    private func loadNextPage() async {
        guard !isLoading else { return }
        isLoading = true
        errorText = nil
        do {
            let items = try await api.collections(page: page)
            let known = Set(collections.map(\.id))
            collections.append(contentsOf: items.filter { !known.contains($0.id) })
            hasMore = !items.isEmpty
            page += 1
        } catch {
            errorText = error.localizedDescription
            hasMore = false
        }
        isLoading = false
    }
}

/// Экран коллекции: шапка и релизы внутри (GET collection/{id}/releases/{page}).
struct CollectionDetailView: View {
    let collection: AniCollection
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
                LazyVStack(alignment: .leading, spacing: 14) {
                    header
                    if let errorText, releases.isEmpty {
                        LoadStateView(message: errorText) { Task { await reload() } }
                    } else if isLoading && releases.isEmpty {
                        ProgressView()
                            .tint(settings.theme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    } else if releases.isEmpty {
                        EmptyStateView(icon: "rectangle.stack", text: "В коллекции пока нет релизов.")
                    } else {
                        PosterGrid(releases: releases)
                        if isLoading {
                            ProgressView().tint(settings.theme.accent).padding(.vertical, 12).frame(maxWidth: .infinity)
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
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle(collection.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task { if releases.isEmpty { await reload() } }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            PosterImage(url: collection.coverURL, cornerRadius: CGFloat(settings.cardCorner) + 4)
                .frame(height: 180)
            VStack(alignment: .leading, spacing: 6) {
                Text(collection.displayTitle)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                if let description = collection.description, !description.isEmpty {
                    Text(description)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(4)
                }
                HStack(spacing: 10) {
                    if let author = collection.creator?.displayName {
                        Label(author, systemImage: "person.fill")
                    }
                    Label("\(collection.releasesCount) релизов", systemImage: "rectangle.stack.fill")
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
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
            let items = try await api.collectionReleases(id: collection.id, page: page)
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
