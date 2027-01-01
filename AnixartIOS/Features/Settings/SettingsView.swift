import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: SettingsStore
    @State private var animelibLoggedIn = AnimelibTokenStore.token != nil
    @State private var showAnimelibLogin = false

    private let themeColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        ZStack {
            ThemeBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    themesSection
                    appearanceSection
                    animelibSection
                    aboutSection
                    resetButton
                }
                .padding(16)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .onAppear { animelibLoggedIn = AnimelibTokenStore.token != nil }
        .navigationTitle("Настройки")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .sheet(isPresented: $showAnimelibLogin, onDismiss: {
            animelibLoggedIn = AnimelibTokenStore.token != nil
        }) {
            AnimelibLoginView()
        }
    }

    // MARK: - Темы

    private var themesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Тема")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            LazyVGrid(columns: themeColumns, spacing: 12) {
                ForEach(AppTheme.all) { theme in
                    Button {
                        withAnimation(.smooth(duration: 0.4)) {
                            settings.themeID = theme.id
                        }
                    } label: {
                        themePreview(theme)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func themePreview(_ theme: AppTheme) -> some View {
        let selected = settings.themeID == theme.id
        return VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(colors: theme.aurora.map { $0.opacity(0.85) },
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(theme.background.opacity(0.25))
                    )
                    .frame(height: 74)
                    .overlay(alignment: .bottomLeading) {
                        HStack(spacing: 4) {
                            Circle().fill(theme.accent).frame(width: 10, height: 10)
                            Circle().fill(theme.accent2).frame(width: 10, height: 10)
                        }
                        .padding(10)
                    }
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.white)
                        .padding(8)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(selected ? theme.accent : Color.white.opacity(0.12), lineWidth: selected ? 2 : 1)
            )
            VStack(alignment: .leading, spacing: 1) {
                Text(theme.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                Text(theme.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
    }

    // MARK: - Внешний вид

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Интерфейс")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            GlassCard {
                VStack(alignment: .leading, spacing: 16) {
                    sliderRow(title: "Сияние фона",
                              value: $settings.auroraIntensity,
                              range: 0...1,
                              percent: true)
                    Divider().overlay(Color.white.opacity(0.10))
                    sliderRow(title: "Скругление карточек",
                              value: $settings.cardCorner,
                              range: 6...28,
                              percent: false)
                    Divider().overlay(Color.white.opacity(0.10))
                    Toggle(isOn: $settings.showRatings) {
                        Text("Рейтинг на постерах")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white)
                    }
                    .tint(settings.theme.accent)
                    Toggle(isOn: $settings.smoothAnimations) {
                        Text("Плавные анимации")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white)
                    }
                    .tint(settings.theme.accent)
                }
            }
        }
    }

    private func sliderRow(title: String, value: Binding<Double>,
                           range: ClosedRange<Double>, percent: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                Spacer()
                Text(percent ? "\(Int((value.wrappedValue * 100).rounded()))%" : "\(Int(value.wrappedValue.rounded()))")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(settings.theme.accent)
                    .monospacedDigit()
            }
            Slider(value: value, in: range)
                .tint(settings.theme.accent)
        }
    }

    // MARK: - Animelib

    private var animelibSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Источник Animelib")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text(animelibLoggedIn
                         ? "Аккаунт подключён. При выборе серии появится источник Animelib с качеством до 4К."
                         : "Войдите в аккаунт Animelib, чтобы смотреть озвучки через плеер Animelib в качестве до 4К.")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.7))
                    if animelibLoggedIn {
                        Button {
                            AnimelibTokenStore.clear()
                            animelibLoggedIn = false
                        } label: {
                            Text("Выйти")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(settings.theme.accent)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            showAnimelibLogin = true
                        } label: {
                            Text("Войти в Animelib")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .glassSurface(cornerRadius: 14, interactive: true)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - О приложении

    private var aboutSection: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                Text("Aninami для iOS")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
                let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
                Text("Версия \(version) (\(build))")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
                Text("Клиент каталога аниме: SwiftUI, Liquid Glass, AVFoundation, Metal.")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
    }

    private var resetButton: some View {
        Button {
            withAnimation(.smooth(duration: 0.35)) { settings.reset() }
        } label: {
            Text("Сбросить настройки")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(settings.theme.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .glassSurface(cornerRadius: 16, interactive: true)
        }
        .buttonStyle(.plain)
    }
}
