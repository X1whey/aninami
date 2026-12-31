import SwiftUI

struct HomeView: View {
    @State private var releases: [Release] = []
    @State private var isLoading = true
    @State private var errorText: String?

    private let api = AnixartAPI()

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if let errorText {
                    LoadStateView(message: errorText) { Task { await load() } }
                } else if isLoading && releases.isEmpty {
                    ProgressView()
                        .tint(Theme.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                } else {
                    SectionTitle(text: "Популярное")
                    PosterGrid(releases: releases)
                }
            }
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Anixart")
        .navigationBarTitleDisplayMode(.large)
        .navigationDestination(for: Release.self) { release in
            ReleaseDetailView(initial: release)
        }
        .refreshable { await load() }
        .task { if releases.isEmpty { await load() } }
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
