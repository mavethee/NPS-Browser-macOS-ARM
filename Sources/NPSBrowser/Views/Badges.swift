import SwiftUI
import AppKit
import NPSCore

enum ThemeStyle {
    static func color(for console: ConsoleType) -> Color {
        switch console {
        case .psv: return Color(red: 0.14, green: 0.48, blue: 0.96)
        case .ps3: return Color(red: 0.42, green: 0.36, blue: 0.92)
        case .psp: return Color(red: 0.12, green: 0.68, blue: 0.66)
        case .psx: return Color(red: 0.90, green: 0.56, blue: 0.16)
        case .psm: return Color(red: 0.24, green: 0.76, blue: 0.52)
        }
    }

    static func icon(for console: ConsoleType) -> String {
        switch console {
        case .psv: return "rectangle.inset.filled.and.person.filled"
        case .ps3: return "gamecontroller.fill"
        case .psp: return "dpad.fill"
        case .psx: return "opticaldisc.fill"
        case .psm: return "iphone.gen2"
        }
    }

    static func icon(for category: ContentCategory) -> String {
        switch category {
        case .games: return "gamecontroller"
        case .dlcs: return "puzzlepiece.extension"
        case .themes: return "paintpalette"
        case .updates: return "arrow.down.app"
        case .demos: return "play.rectangle"
        case .avatars: return "person.crop.square"
        }
    }
}

struct SubtleTag: View {
    let text: String
    var tint: Color = .secondary

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule(style: .continuous)
                    .fill(tint == .secondary ? Color.primary.opacity(0.08) : tint.opacity(0.16))
            )
    }
}

struct ConsoleBadgeIcon: View {
    let console: ConsoleType

    var body: some View {
        let tint = ThemeStyle.color(for: console)
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(tint.gradient)
                .frame(width: 22, height: 22)
            Image(systemName: ThemeStyle.icon(for: console))
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white)
        }
    }
}

struct ArtworkThumbnailView: View {
    @EnvironmentObject private var appState: AppState
    let item: CatalogItem
    var size: CGFloat = 42
    var cornerRadius: CGFloat = 8

    @State private var image: NSImage?

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            } else {
                let tint = ThemeStyle.color(for: item.console)
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.28), tint.opacity(0.10)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: size, height: size)
                    .overlay(
                        VStack(spacing: 2) {
                            Image(systemName: ThemeStyle.icon(for: item.category))
                                .font(.system(size: max(12, size * 0.34), weight: .medium))
                                .foregroundColor(tint.opacity(0.85))
                            if size >= 100 {
                                Text(item.console.rawValue)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundColor(.secondary)
                            }
                        }
                    )
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
        )
        .task(id: item.id) {
            image = nil
            let fetched = await appState.artworkService.fetchImage(for: item)
            if !Task.isCancelled {
                image = fetched
            }
        }
    }
}
