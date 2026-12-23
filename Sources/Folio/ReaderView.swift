import FolioCore
import SwiftUI
import UIKit

struct ReaderView: View {
    enum Sheet: String, Identifiable {
        case text, contents
        var id: String { rawValue }
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let bookID: UUID
    @State private var sheet: Sheet?
    @State private var jump = 0

    var body: some View {
        if let book = model.book(bookID) {
            reader(book)
        } else {
            Color.white.onAppear { dismiss() }
        }
    }

    private func reader(_ book: Book) -> some View {
        let page = book.kind == .epub ? model.style.page : ReaderStyle.Page.white
        let accent = Color(rgb: page.isDark ? book.tint : book.cardTone)
        return ZStack(alignment: .top) {
            Color(hex: page.background).ignoresSafeArea()
            content(book).ignoresSafeArea(edges: book.kind == .epub ? .all : .bottom)
            chrome(book)
        }
        .overlay(alignment: .bottomLeading) {
            if book.units > 0 {
                GeometryReader { proxy in
                    accent.frame(width: proxy.size.width * book.progress, height: 3)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .preferredColorScheme(page.isDark ? .dark : .light)
        .onAppear {
            model.move(book.id, unit: book.unit, offset: book.offset)
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .text:
                TextSheet().presentationDetents([.height(430)]).presentationDragIndicator(.visible)
            case .contents:
                ContentsSheet(bookID: book.id) { unit, offset in
                    model.move(book.id, unit: unit, offset: offset)
                    jump += 1
                    sheet = nil
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
        }
    }

    @ViewBuilder private func content(_ book: Book) -> some View {
        let directory = model.directory(of: book)
        switch book.kind {
        case .epub:
            if book.spine.indices.contains(book.unit) {
                let accent = Tone.hex(model.style.page.isDark ? book.tint : book.cardTone)
                EPUBPage(
                    bookDirectory: directory,
                    chapter: directory.appending(path: Importer.unpackedName).appending(path: book.spine[book.unit]),
                    spine: book.spine,
                    css: model.style.css(accent: accent),
                    banner: banner(for: book, in: directory),
                    hasNext: book.unit + 1 < book.spine.count,
                    start: book.offset,
                    jump: jump,
                    background: UIColor(Color(hex: model.style.page.background)),
                    onScroll: { place in model.move(book.id, unit: book.unit, offset: place) },
                    onNext: { model.move(book.id, unit: book.unit + 1, offset: 0) },
                    onOpen: { index in model.move(book.id, unit: index, offset: 0) }
                )
            }
        case .pdf:
            PDFPage(file: model.fileURL(of: book), page: book.unit, jump: jump) { index in
                model.move(book.id, unit: index, offset: index == book.units - 1 ? 1 : 0)
            }
            .padding(.top, 52)
        case .document:
            DocumentPage(file: model.fileURL(of: book)).padding(.top, 52)
        }
    }

    private func chrome(_ book: Book) -> some View {
        HStack(spacing: 8) {
            Button {
                dismiss()
            } label: {
                RoundIcon(symbol: "chevron.left", glass: true)
            }
            .accessibilityLabel("Back to your books")
            Spacer()
            if book.kind == .epub {
                Button {
                    sheet = .text
                } label: {
                    RoundIcon(symbol: "textformat.size", glass: true)
                }
                .accessibilityLabel("Text settings")
            }
            if book.kind != .document {
                Button {
                    sheet = .contents
                } label: {
                    RoundIcon(symbol: "list.bullet", glass: true)
                }
                .accessibilityLabel("Chapters and bookmarks")
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    private func banner(for book: Book, in directory: URL) -> String {
        func escaped(_ text: String) -> String {
            text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        }
        let cover = directory.appending(path: Importer.coverName).absoluteString
        let art = book.hasCover ? "<div id=\"folio-art\" class=\"folio\" style=\"background-image:url('\(cover)')\"></div>" : ""
        let credit = book.author.isEmpty ? book.title : "\(book.title) · \(book.author)"
        return """
        <div id="folio-banner" class="folio\(book.hasCover ? "" : " bare")">\(art)\
        <p id="folio-kicker" class="folio">PART \(book.unit + 1) OF \(book.units)</p>\
        <p id="folio-book" class="folio">\(escaped(credit))</p></div>
        """
    }
}

struct TextSheet: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 0) {
            Text("Text").font(.heading(22))
            label("Size")
            HStack(spacing: 12) {
                Text("A").font(.system(size: 13, weight: .semibold))
                Slider(value: $model.style.size, in: ReaderStyle.sizes, step: 1).accessibilityLabel("Text size")
                Text("A").font(.system(size: 22, weight: .semibold))
            }
            label("Page")
            HStack(spacing: 8) {
                ForEach(ReaderStyle.Page.allCases, id: \.self) { page in
                    let selected = model.style.page == page
                    Button {
                        model.style.page = page
                    } label: {
                        Text("Aa")
                            .font(.system(size: 16, weight: .bold, design: .serif))
                            .foregroundStyle(Color(hex: page.ink))
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(Color(hex: page.background), in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(selected ? Color.primary : Color.primary.opacity(0.12), lineWidth: selected ? 3 : 1))
                    }
                    .accessibilityLabel("\(page.rawValue.capitalized) page")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            label("Typeface")
            options(ReaderStyle.Face.allCases, selection: $model.style.face)
            label("Spacing")
            options(ReaderStyle.Spacing.allCases, selection: $model.style.spacing)
            Spacer(minLength: 0)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .padding(.top, 26)
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 18).padding(.bottom, 8)
    }

    private func options<Option: RawRepresentable<String> & Hashable>(_ all: [Option], selection: Binding<Option>) -> some View {
        HStack(spacing: 8) {
            ForEach(all, id: \.self) { option in
                let selected = selection.wrappedValue == option
                Button {
                    selection.wrappedValue = option
                } label: {
                    Text(option.rawValue.capitalized)
                        .font(.subheadline.weight(selected ? .bold : .medium))
                        .foregroundStyle(selected ? Color(.systemBackground) : Color.primary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(selected ? Color.primary : Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
                }
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

struct ContentsSheet: View {
    private struct Row: Identifiable {
        let id: Int
        let title: String
        let unit: Int
    }

    @Environment(AppModel.self) private var model
    let bookID: UUID
    let go: (Int, Double) -> Void
    @State private var showingBookmarks = false

    var body: some View {
        if let book = model.book(bookID) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) {
                    BookCard(book: book, size: .strip)
                        .frame(width: 64, height: 86)
                        .overlay { Color(rgb: book.cardTone).opacity(book.hasCover ? 0 : 1).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous)) }
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(book.title).font(.heading(24)).lineLimit(2)
                        Text(subtitle(book)).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 30)
                HStack(spacing: 8) {
                    Chip(title: book.kind == .pdf ? "Pages" : "Chapters", selected: !showingBookmarks) { showingBookmarks = false }
                    Chip(title: "Bookmarks \(book.bookmarks.count)", selected: showingBookmarks) { showingBookmarks = true }
                }
                .padding(.vertical, 16)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if showingBookmarks {
                            bookmarks(book)
                        } else {
                            ForEach(rows(book)) { row in
                                line(title: row.title, number: row.unit + 1, current: row.unit == currentRow(book), accent: Color(rgb: book.cardTone)) {
                                    go(row.unit, 0)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .preferredColorScheme(.light)
        }
    }

    private func subtitle(_ book: Book) -> String {
        let count = book.kind == .pdf ? "\(book.units) pages" : "\(book.units) parts"
        return book.author.isEmpty ? count : "\(book.author) · \(count)"
    }

    private func rows(_ book: Book) -> [Row] {
        var result: [Row] = []
        for (index, chapter) in book.contents.enumerated() {
            let unit: Int? = book.kind == .pdf ? Int(chapter.path) : book.spine.firstIndex(of: chapter.path)
            if let unit { result.append(Row(id: index, title: chapter.title, unit: unit)) }
        }
        if !result.isEmpty { return result }
        let name = book.kind == .pdf ? "Page" : "Part"
        return (0..<book.units).map { Row(id: $0, title: "\(name) \($0 + 1)", unit: $0) }
    }

    /// The last listed row at or before the reader's place, so a chapter stays marked while reading inside it.
    private func currentRow(_ book: Book) -> Int? {
        let units = rows(book).map(\.unit).filter { $0 <= book.unit }
        return units.max()
    }

    @ViewBuilder private func bookmarks(_ book: Book) -> some View {
        Button {
            let place = book.kind == .pdf ? "Page \(book.unit + 1)" : "Part \(book.unit + 1), \(Int((book.offset * 100).rounded()))% in"
            model.addBookmark(to: book.id, label: place)
        } label: {
            Label("Bookmark this place", systemImage: "bookmark.fill")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(Palette.ink, in: Capsule())
        }
        .buttonStyle(.plain)
        .padding(.bottom, 8)
        if book.bookmarks.isEmpty {
            Text("No bookmarks in this book yet.").font(.subheadline).foregroundStyle(.secondary).padding(.top, 20).frame(maxWidth: .infinity)
        }
        ForEach(book.bookmarks) { bookmark in
            HStack {
                line(title: bookmark.label, number: nil, current: false, accent: .clear) { go(bookmark.unit, bookmark.offset) }
                Button {
                    model.removeBookmark(bookmark, from: book.id)
                } label: {
                    Image(systemName: "trash").foregroundStyle(.secondary).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete bookmark \(bookmark.label)")
            }
        }
    }

    private func line(title: String, number: Int?, current: Bool, accent: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if current { Circle().fill(accent).frame(width: 8, height: 8) }
                Text(title).font(.body.weight(current ? .heavy : .medium)).multilineTextAlignment(.leading)
                Spacer(minLength: 12)
                if let number { Text("\(number)").font(.subheadline).monospacedDigit().foregroundStyle(.secondary) }
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) { Palette.line.frame(height: 1) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(current ? .isSelected : [])
    }
}
