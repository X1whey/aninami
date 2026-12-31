import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var settings: SettingsStore
    @ObservedObject private var history = HistoryStore.shared
    @State private var releases: [Release] = []
    @State private var isLoading = true
    @State private var errorText: String?

    private let api = AnixartAPI()

    var body: some View {
        ZStack {
            ThemeBackground()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if !history.entries.isEmpty {
                        continueRow
                    }
                    if let errorText {
                        LoadStateView(message: errorText) { Task { await load() } }
                    } else if isLoading && releases.isEmpty {
                        loadingPlaceholders
                    } else {
                        SectionTitle(text: "Популярное")
                        PosterGrid(releases: releases)
                    }
                }
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Anixart")
        .navigationBarTitleDisplayMode(.large)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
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
        .navigationDestination(for: Release.self) { release in
            ReleaseDetailView(initial: release)
        }
        .refreshable { await load() }
        .task { if releases.isEmpty { await load() } }
    }

    private var continueRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "Продолжить просмотр")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(history.entries.prefix(10)) { entry in
                        NavigationLink(value: Release.placeholder(id: entry.releaseID, title: entry.title, image: entry.poster)) {
                            VStack(alignment: .leading, spacing: 6) {
                                ZStack(alignment: .bottom) {
                                    PosterImage(url: entry.posterURL, cornerRadius: CGFloat(settings.cardCorner))
                                        .frame(width: 120, height: 172)
                                    Text("\(entry.position) серия")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .glassCapsule(tint: nil, interactive: false)
                                        .padding(6)
                                }
                                Text(entry.title)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.9))
                                    .lineLimit(2)
                                    .frame(width: 120, alignment: .leading)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var loadingPlaceholders: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Популярное")
            HStack(spacing: 12) {
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: CGFloat(settings.cardCorner), style: .continuous)
                        .fill(Color.white.opacity(0.07))
                        .aspectRatio(2.0 / 3.0, contentMode: .fit)
                        .shimmer()
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func load() async {
        isLoading = true
        errorText = nil
        do {
            releases = try await api.catalog(page: 0)
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }
}

extension View {
    func shimmer() -> some View {
        self.overlay(
            LinearGradient(
                colors: [.clear, .white.opacity(0.10), .clear],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            .rotationEffect(.degrees(15))
            .allowsHitTesting(false)
        )
    }
}
