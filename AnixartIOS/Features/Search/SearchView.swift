import SwiftUI

struct SearchView: View {
    @State private var query = ""
    @State private var releases: [Release] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var searchTask: Task<Void, Never>?

    private let api = AnixartAPI()

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if let errorText {
                    LoadStateView(message: errorText) { performSearch() }
                } else if isLoading {
                    ProgressView()
                        .tint(Theme.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                } else if releases.isEmpty {
                    Text(query.isEmpty ? "Введите название аниме" : "Ничего не найдено")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                } else {
                    PosterGrid(releases: releases)
                }
            }
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Поиск")
        .navigationBarTitleDisplayMode(.large)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Что посмотрим?")
        .onChange(of: query) { _, _ in
            searchTask?.cancel()
            searchTask = Task {
                try? await Task.sleep(nanoseconds: 450_000_000)
                if Task.isCancelled { return }
                performSearch()
            }
        }
        .navigationDestination(for: Release.self) { release in
            ReleaseDetailView(initial: release)
        }
    }

    private func performSearch() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            releases = []
            errorText = nil
            return
        }
        isLoading = true
        errorText = nil
        Task {
            do {
                let result = try await api.search(query: text, page: 0)
                if text == query.trimmingCharacters(in: .whitespacesAndNewlines) {
                    releases = result
                }
            } catch {
                if text == query.trimmingCharacters(in: .whitespacesAndNewlines) {
                    errorText = error.localizedDescription
                }
            }
            isLoading = false
        }
    }
}
