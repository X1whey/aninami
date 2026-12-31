import SwiftUI

struct SearchView: View {
    /// Строка запроса. На iOS 26 приходит из системного поля вкладки поиска.
    @Binding var query: String
    /// Своё поле ввода: нужно только на старых iOS, где нет вкладки поиска.
    var showsField: Bool = true
    @EnvironmentObject private var settings: SettingsStore
    @State private var releases: [Release] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var searchTask: Task<Void, Never>?

    private let api = AnixartAPI()

    var body: some View {
        ZStack {
            ThemeBackground()
            VStack(spacing: 0) {
                if showsField {
                    searchField
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if let errorText {
                            LoadStateView(message: errorText) { performSearch() }
                        } else if isLoading {
                            ProgressView()
                                .tint(settings.theme.accent)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 60)
                        } else if releases.isEmpty {
                            emptyState
                        } else {
                            PosterGrid(releases: releases)
                                .padding(.top, 6)
                        }
                    }
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
            }
        }
        .navigationTitle(showsField ? "Поиск" : "")
        .navigationBarTitleDisplayMode(showsField ? .large : .inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ProfileAvatarButton()
            }
        }
        .onChange(of: query) { _, _ in
            searchTask?.cancel()
            searchTask = Task {
                try? await Task.sleep(nanoseconds: 450_000_000)
                if Task.isCancelled { return }
                performSearch()
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.white.opacity(0.55))
            TextField("Что посмотрим?", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .foregroundStyle(.white)
                .submitLabel(.search)
            if !query.isEmpty {
                Button {
                    query = ""
                    releases = []
                    errorText = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.white.opacity(0.5))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .glassSurface(cornerRadius: 18, interactive: true)
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: query.isEmpty ? "sparkle.magnifyingglass" : "magnifyingglass")
                .font(.system(size: 34))
                .foregroundStyle(.white.opacity(0.35))
            Text(query.isEmpty ? "Введите название аниме" : "Ничего не найдено")
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.65))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 70)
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
