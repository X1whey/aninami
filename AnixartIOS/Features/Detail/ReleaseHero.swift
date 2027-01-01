import SwiftUI

/// Шапка карточки релиза как в Anixart: постер по центру на размытом фоне,
/// под ним название, оригинал и возраст, ряд кнопок (список, закладка с числом, комментарии)
/// и большая кнопка «Воспроизвести».
struct ReleaseHero: View {
    let release: Release
    let listStatus: Int?
    let isFavorite: Bool
    let listBusy: Bool
    let favoriteBusy: Bool
    let playTitle: String
    let playEnabled: Bool
    let onSelectList: (BookmarkList?) -> Void
    let onToggleFavorite: () -> Void
    let onComments: () -> Void
    let onPlay: () -> Void

    @EnvironmentObject private var settings: SettingsStore

    private var currentList: BookmarkList? {
        guard let listStatus else { return nil }
        return BookmarkList(rawValue: listStatus)
    }

    private var listColor: Color { Color(hex: 0x7C8CFF) }
    private var bookmarkColor: Color { Color(hex: 0xF5B83D) }

    var body: some View {
        VStack(spacing: 0) {
            posterBlock
            titleBlock
                .padding(.top, 14)
            actionRow
                .padding(.top, 16)
            playButton
                .padding(.top, 14)
        }
    }

    // MARK: - Постер на размытом фоне

    private var posterBlock: some View {
        ZStack {
            // Задник: та же картинка, размытая и притушенная книзу.
            Group {
                if let url = release.posterURL {
                    AsyncImage(url: url, transaction: Transaction(animation: .easeIn(duration: 0.3))) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFill()
                        } else {
                            Color.clear
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 320)
            .clipped()
            .blur(radius: 55)
            .opacity(0.55)
            .frame(maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(false)

            PosterImage(url: release.posterURL, cornerRadius: 24)
                .aspectRatio(2.0 / 3.0, contentMode: .fit)
                .containerRelativeFrame(.horizontal) { length, _ in length * 0.56 }
                .shadow(color: .black.opacity(0.45), radius: 22, y: 12)
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Название

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(release.title)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .center, spacing: 8) {
                if let original = release.originalTitle {
                    Text(original)
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(2)
                }
                if let age = release.ageText {
                    Text(age)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
    }

    // MARK: - Кнопки

    private var actionRow: some View {
        HStack(spacing: 10) {
            listMenu
            Spacer(minLength: 0)
            favoriteButton
            commentsButton
        }
        .padding(.horizontal, 16)
    }

    private var listMenu: some View {
        Menu {
            ForEach(BookmarkList.allCases, id: \.rawValue) { list in
                Button {
                    onSelectList(list)
                } label: {
                    if currentList == list {
                        Label(list.title, systemImage: "checkmark")
                    } else {
                        Text(list.title)
                    }
                }
            }
            if currentList != nil {
                Button(role: .destructive) {
                    onSelectList(nil)
                } label: {
                    Label("Убрать из списка", systemImage: "xmark")
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: currentList == nil ? "plus" : "chevron.down")
                    .font(.system(size: 12, weight: .bold))
                Text(currentList?.title ?? "В список")
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(listColor)
            .padding(.horizontal, 16)
            .frame(height: 44)
            .background(
                Capsule().fill(listColor.opacity(currentList == nil ? 0.10 : 0.16))
            )
            .overlay(
                Capsule().strokeBorder(listColor.opacity(0.55), lineWidth: 1.5)
            )
            .opacity(listBusy ? 0.5 : 1)
        }
        .disabled(listBusy)
    }

    private var favoriteButton: some View {
        Button {
            onToggleFavorite()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isFavorite ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 14, weight: .semibold))
                if let count = release.favoritesCount, count > 0 {
                    Text(Self.countText(count))
                        .font(.system(size: 15, weight: .semibold))
                }
            }
            .foregroundStyle(bookmarkColor)
            .padding(.horizontal, 16)
            .frame(height: 44)
            .background(
                Capsule().fill(bookmarkColor.opacity(isFavorite ? 0.22 : 0.12))
            )
            .overlay(
                Capsule().strokeBorder(bookmarkColor.opacity(0.55), lineWidth: 1.5)
            )
            .opacity(favoriteBusy ? 0.5 : 1)
        }
        .buttonStyle(.plain)
        .disabled(favoriteBusy)
        .accessibilityLabel(isFavorite ? "Убрать из избранного" : "В избранное")
    }

    private var commentsButton: some View {
        Button {
            onComments()
        } label: {
            Image(systemName: "text.bubble")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.white.opacity(0.10)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Комментарии")
    }

    private var playButton: some View {
        Button {
            onPlay()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "play.fill")
                    .font(.system(size: 15, weight: .bold))
                Text(playTitle)
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(
                Capsule().fill(settings.theme.accent)
            )
            .opacity(playEnabled ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(!playEnabled)
        .padding(.horizontal, 16)
    }

    static func countText(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.groupingSeparator = " "
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}
