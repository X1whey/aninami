import SwiftUI

/// Расписание выхода серий по дням недели (GET schedule).
struct ScheduleView: View {
    @EnvironmentObject private var settings: SettingsStore
    @State private var week: ScheduleWeek?
    @State private var day: Int = ScheduleView.todayIndex()
    @State private var isLoading = true
    @State private var errorText: String?

    private let api = AnixartAPI()
    private let dayTitles = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            ChipBar(items: Array(0..<7), selection: $day, title: { dayTitles[$0] })
                .padding(.top, 4)

            if let errorText {
                LoadStateView(message: errorText) { Task { await load() } }
            } else if isLoading && week == nil {
                ProgressView()
                    .tint(settings.theme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 50)
            } else if let week {
                let releases = week.releases(forDay: day)
                if releases.isEmpty {
                    EmptyStateView(icon: "calendar", text: "На этот день серий нет.")
                } else {
                    Text(dayTitles[day] + ", \(releases.count) " + episodesWord(releases.count))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(.horizontal, 16)
                    PosterGrid(releases: releases)
                }
            }
        }
        .task { if week == nil { await load() } }
        .refreshable { await load() }
    }

    private static func todayIndex() -> Int {
        // Calendar.weekday: 1 — воскресенье, 2 — понедельник.
        let weekday = Calendar.current.component(.weekday, from: Date())
        return (weekday + 5) % 7
    }

    private func episodesWord(_ count: Int) -> String {
        let mod10 = count % 10
        let mod100 = count % 100
        if mod10 == 1 && mod100 != 11 { return "релиз" }
        if (2...4).contains(mod10) && !(12...14).contains(mod100) { return "релиза" }
        return "релизов"
    }

    private func load() async {
        isLoading = true
        errorText = nil
        do {
            week = try await api.scheduleWeek()
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }
}
