import FolioCore
import SwiftUI

enum Palette {
    static let ink = Color(red: 0.09, green: 0.09, blue: 0.11)
    static let muted = Color(red: 0.45, green: 0.45, blue: 0.48)
    static let chip = Color(red: 0.95, green: 0.95, blue: 0.96)
    static let line = Color(red: 0.92, green: 0.92, blue: 0.93)
}

extension Color {
    init(rgb: [Double]) {
        self.init(red: rgb.count > 0 ? rgb[0] : 0, green: rgb.count > 1 ? rgb[1] : 0, blue: rgb.count > 2 ? rgb[2] : 0)
    }

    init(hex: String) {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
        self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}

extension Font {
    static func heading(_ size: CGFloat) -> Font {
        .system(size: size, weight: .heavy)
    }
}

struct RoundIcon: View {
    let symbol: String
    var glass = false
    var size: CGFloat = 42

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.38, weight: .semibold))
            .frame(width: size, height: size)
            .background(glass ? AnyShapeStyle(.regularMaterial) : AnyShapeStyle(Palette.chip), in: Circle())
            .shadow(color: .black.opacity(glass ? 0.14 : 0), radius: 6, y: 2)
            .contentShape(Circle())
    }
}

struct Chip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .foregroundStyle(selected ? Color.white : Palette.ink)
                .background(selected ? Palette.ink : Palette.chip, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A book as a picture that melts into its own colour, with the title on top.
struct BookCard: View {
    enum Size {
        case hero, tile, strip
    }

    @Environment(AppModel.self) private var model
    let book: Book
    var size = Size.tile

    var body: some View {
        Color(rgb: book.cardTone)
            .overlay { art }
            .overlay(alignment: .bottomLeading) { words }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var art: some View {
        if let image = model.cover(of: book) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.45), .init(color: .clear, location: 0.8)], startPoint: .top, endPoint: .bottom))
                .accessibilityHidden(true)
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 3) {
            if !book.author.isEmpty {
                Text(book.author).font(.caption).opacity(0.82).lineLimit(1)
            }
            Text(book.title)
                .font(.system(size: size == .hero ? 26 : 17, weight: .bold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if size != .strip {
                HStack(spacing: 8) {
                    Text(book.status).font(.caption)
                    Spacer(minLength: 0)
                    if size == .hero {
                        Text(book.started ? "Continue" : "Start")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(Palette.ink)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(.white, in: Capsule())
                    } else {
                        Text(book.kind.label)
                            .font(.system(size: 10, weight: .bold))
                            .kerning(0.6)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 5))
                    }
                }
                .padding(.top, 4)
                if book.units > 0 {
                    Capsule().fill(.white.opacity(0.28)).frame(height: 3)
                        .overlay(alignment: .leading) {
                            GeometryReader { proxy in
                                Capsule().fill(.white).frame(width: proxy.size.width * book.progress)
                            }
                        }
                        .padding(.top, 6)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(14)
    }
}
