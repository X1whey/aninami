import SwiftUI
import UIKit

/// Готовые темы приложения. Цвета подобраны вокруг фирменного кармина Anixart.
struct AppTheme: Identifiable, Equatable {
    let id: String
    let name: String
    let subtitle: String
    let accent: Color
    let accent2: Color
    let background: Color
    let aurora: [Color]

    static let all: [AppTheme] = [
        AppTheme(
            id: "aurora", name: "Аврора", subtitle: "северное сияние",
            accent: Color(hex: 0x7C8CFF), accent2: Color(hex: 0x4FE3C1),
            background: Color(hex: 0x060A15),
            aurora: [Color(hex: 0x4FE3C1), Color(hex: 0x5B7CFF), Color(hex: 0xB46BFF)]
        ),
        AppTheme(
            id: "carmine", name: "Кармин", subtitle: "родной Anixart",
            accent: Color(hex: 0xF04E5C), accent2: Color(hex: 0xFF9A5C),
            background: Color(hex: 0x0E0E11),
            aurora: [Color(hex: 0xF04E5C), Color(hex: 0x8A2E6B), Color(hex: 0x3B1B6B)]
        ),
        AppTheme(
            id: "sunset", name: "Закат", subtitle: "тёплый вечер",
            accent: Color(hex: 0xFF8A3D), accent2: Color(hex: 0xFF4E8A),
            background: Color(hex: 0x120A10),
            aurora: [Color(hex: 0xFFB347), Color(hex: 0xFF5E7A), Color(hex: 0x8A3DFF)]
        ),
        AppTheme(
            id: "ocean", name: "Океан", subtitle: "глубокая ночь",
            accent: Color(hex: 0x3EA6FF), accent2: Color(hex: 0x35E0D0),
            background: Color(hex: 0x040B13),
            aurora: [Color(hex: 0x1E6BFF), Color(hex: 0x19C6C6), Color(hex: 0x25408F)]
        )
    ]

    static func byID(_ id: String) -> AppTheme {
        all.first { $0.id == id } ?? all[0]
    }
}

/// Настройки внешнего вида, сохраняются в UserDefaults.
@MainActor
final class SettingsStore: ObservableObject {
    @Published var themeID: String {
        didSet { UserDefaults.standard.set(themeID, forKey: "anixart.theme") }
    }
    @Published var auroraIntensity: Double {
        didSet { UserDefaults.standard.set(auroraIntensity, forKey: "anixart.aurora") }
    }
    @Published var cardCorner: Double {
        didSet { UserDefaults.standard.set(cardCorner, forKey: "anixart.corner") }
    }
    @Published var showRatings: Bool {
        didSet { UserDefaults.standard.set(showRatings, forKey: "anixart.ratings") }
    }
    @Published var smoothAnimations: Bool {
        didSet { UserDefaults.standard.set(smoothAnimations, forKey: "anixart.animations") }
    }

    init() {
        let defaults = UserDefaults.standard
        themeID = defaults.string(forKey: "anixart.theme") ?? "aurora"
        auroraIntensity = defaults.object(forKey: "anixart.aurora") as? Double ?? 0.8
        cardCorner = defaults.object(forKey: "anixart.corner") as? Double ?? 16
        showRatings = defaults.object(forKey: "anixart.ratings") as? Bool ?? true
        smoothAnimations = defaults.object(forKey: "anixart.animations") as? Bool ?? true
    }

    var theme: AppTheme { AppTheme.byID(themeID) }

    var animation: Animation? {
        smoothAnimations ? .smooth(duration: 0.35) : nil
    }

    func reset() {
        themeID = "aurora"
        auroraIntensity = 0.8
        cardCorner = 16
        showRatings = true
        smoothAnimations = true
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}

/// Живой фон: базовый цвет и плавно дышащие пятна «сияния».
struct ThemeBackground: View {
    @EnvironmentObject private var settings: SettingsStore
    @State private var drift = false

    var body: some View {
        let theme = settings.theme
        ZStack {
            theme.background.ignoresSafeArea()
            GeometryReader { geo in
                ZStack {
                    blob(theme.aurora[0], size: geo.size.width * 0.95)
                        .offset(x: drift ? -geo.size.width * 0.28 : geo.size.width * 0.10,
                                y: drift ? -geo.size.height * 0.10 : geo.size.height * 0.02)
                    blob(theme.aurora[1], size: geo.size.width * 0.85)
                        .offset(x: drift ? geo.size.width * 0.30 : -geo.size.width * 0.05,
                                y: drift ? geo.size.height * 0.12 : geo.size.height * 0.30)
                    blob(theme.aurora[2], size: geo.size.width * 0.75)
                        .offset(x: drift ? geo.size.width * 0.05 : geo.size.width * 0.20,
                                y: drift ? geo.size.height * 0.62 : geo.size.height * 0.50)
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .blur(radius: 90)
            }
            .opacity(max(0, min(settings.auroraIntensity, 1)) * 0.55)
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
        .onAppear {
            guard settings.smoothAnimations else { return }
            withAnimation(.easeInOut(duration: 14).repeatForever(autoreverses: true)) {
                drift = true
            }
        }
    }

    private func blob(_ color: Color, size: CGFloat) -> some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
    }
}

// MARK: - Жидкое стекло

@available(iOS 26.0, *)
private func makeGlass(tint: Color?, interactive: Bool) -> Glass {
    var glass: Glass = .regular
    if let tint { glass = glass.tint(tint) }
    if interactive { glass = glass.interactive() }
    return glass
}

extension View {
    /// Стеклянная поверхность: Liquid Glass на iOS 26, материал на старых версиях.
    @ViewBuilder
    func glassSurface(cornerRadius: CGFloat = 20, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(makeGlass(tint: tint, interactive: interactive), in: .rect(cornerRadius: cornerRadius))
        } else {
            self
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                )
        }
    }

    @ViewBuilder
    func glassCapsule(tint: Color? = nil, interactive: Bool = true) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(makeGlass(tint: tint, interactive: interactive), in: .capsule)
        } else {
            self
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        }
    }
}

/// Квадратная стеклянная кнопка-иконка.
struct GlassIconButton: View {
    let systemName: String
    var size: CGFloat = 42
    let action: () -> Void
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .glassSurface(cornerRadius: size / 2, interactive: true)
        }
        .buttonStyle(.plain)
        .tint(settings.theme.accent)
    }
}

/// Главная акцентная кнопка (стеклянная, тонированная темой).
struct ProminentGlassButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                Text(title)
            }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(
                LinearGradient(
                    colors: [settings.theme.accent, settings.theme.accent2],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.25), lineWidth: 1)
            )
            .shadow(color: settings.theme.accent.opacity(0.35), radius: 12, y: 6)
        }
        .buttonStyle(.plain)
    }
}

/// Загрузка постера с кэшем и плавным появлением.
struct PosterImage: View {
    let url: URL?
    var cornerRadius: CGFloat = 16

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.white.opacity(0.06)
                if let url {
                    AsyncImage(url: url, transaction: Transaction(animation: .easeIn(duration: 0.25))) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        case .failure:
                            Image(systemName: "photo")
                                .font(.system(size: min(geo.size.width, geo.size.height) * 0.3))
                                .foregroundStyle(.white.opacity(0.35))
                        default:
                            ProgressView().tint(.white.opacity(0.4))
                        }
                    }
                } else {
                    Image(systemName: "photo")
                        .font(.system(size: min(geo.size.width, geo.size.height) * 0.3))
                        .foregroundStyle(.white.opacity(0.35))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        )
    }
}
