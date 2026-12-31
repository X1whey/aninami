import SwiftUI
import UIKit

/// Цвета из оригинального Anixart (values/colors.xml): кармин #f04e5c.
enum Theme {
    static let accent = Color(hex: 0xF04E5C)
    static let accentSoft = Color(hex: 0xF04E5C).opacity(0.16)
    static let background = Color(hex: 0x0E0E11)
    static let surface = Color(hex: 0x1A1A1F)
    static let surfaceHigh = Color(hex: 0x24242B)
    static let separator = Color.white.opacity(0.08)
    static let text = Color.white
    static let textSecondary = Color(white: 0.62)
    static let textTertiary = Color(white: 0.45)
    static let gold = Color(hex: 0xF5B301)
    static let green = Color(hex: 0x35C759)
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

extension View {
    func cardBackground() -> some View {
        self.background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Загрузка постера с кэшем и плавным появлением.
struct PosterImage: View {
    let url: URL?
    var cornerRadius: CGFloat = 10

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Theme.surfaceHigh
                if let url {
                    AsyncImage(url: url, transaction: Transaction(animation: .easeIn(duration: 0.2))) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        case .failure:
                            Image(systemName: "photo")
                                .font(.system(size: min(geo.size.width, geo.size.height) * 0.3))
                                .foregroundStyle(Theme.textTertiary)
                        default:
                            ProgressView().tint(Theme.textTertiary)
                        }
                    }
                } else {
                    Image(systemName: "photo")
                        .font(.system(size: min(geo.size.width, geo.size.height) * 0.3))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}
