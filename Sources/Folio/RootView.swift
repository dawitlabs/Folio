import FolioCore
import SwiftUI
import UniformTypeIdentifiers

struct OpenBook: Identifiable {
    let id: UUID
}

struct RootView: View {
    enum Tab: String, CaseIterable {
        case home = "Home", shelf = "Shelf"
    }

    @Environment(AppModel.self) private var model
    @State private var tab = Tab.home
    @State private var picking = false
    @State private var reading: OpenBook?

    private static let types: [UTType] = [.pdf, .epub, .rtf, .plainText,
                                          UTType("org.openxmlformats.wordprocessingml.document"),
                                          UTType("com.microsoft.word.doc")].compactMap { $0 }

    var body: some View {
        @Bindable var model = model
        ZStack(alignment: .bottom) {
            Group {
                switch tab {
                case .home: HomeView(open: open, add: { picking = true })
                case .shelf: ShelfView(open: open, add: { picking = true })
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            dock
        }
        .background(Color.white)
        .tint(Palette.ink)
        .fileImporter(isPresented: $picking, allowedContentTypes: Self.types, allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task { await model.add(urls) }
        }
        .fullScreenCover(item: $reading, onDismiss: model.save) { open in
            ReaderView(bookID: open.id)
        }
        .alert("Could not open that file", isPresented: Binding(get: { model.importFailures > 0 }, set: { if !$0 { model.importFailures = 0 } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Folio reads PDF, EPUB, Word, RTF and text files that are not copy-protected.")
        }
    }

    private func open(_ book: Book) {
        reading = OpenBook(id: book.id)
    }

    private var dock: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(Tab.allCases, id: \.self) { item in
                    Button {
                        tab = item
                    } label: {
                        Text(item.rawValue)
                            .font(.footnote.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .foregroundStyle(tab == item ? Palette.ink : Palette.muted)
                            .background(tab == item ? Palette.chip : .clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(tab == item ? .isSelected : [])
                }
            }
            .padding(5)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.14), radius: 8, y: 2)

            Button {
                picking = true
            } label: {
                if model.importing {
                    ProgressView().frame(width: 52, height: 52).background(.regularMaterial, in: Circle())
                } else {
                    RoundIcon(symbol: "plus", glass: true, size: 52)
                }
            }
            .buttonStyle(.plain)
            .disabled(model.importing)
            .accessibilityLabel(model.importing ? "Adding books" : "Add a book")
        }
        .frame(maxWidth: 420)
        .padding(.horizontal, 18)
        .padding(.bottom, 8)
    }
}

struct EmptyShelf: View {
    let add: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "books.vertical").font(.system(size: 40, weight: .semibold)).foregroundStyle(Palette.muted)
            Text("No books yet").font(.heading(22))
            Text("Add a PDF, EPUB or Word file from your iPhone and it shows up here.")
                .font(.subheadline)
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
            Button(action: add) {
                Text("Add a book")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 12)
                    .background(Palette.ink, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
        }
        .padding(.horizontal, 30)
        .padding(.top, 90)
        .frame(maxWidth: .infinity)
    }
}

struct HomeView: View {
    @Environment(AppModel.self) private var model
    let open: (Book) -> Void
    let add: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Reading").font(.heading(34)).kerning(-1).padding(.bottom, 14)
                if let current = model.library.current {
                    Button {
                        open(current)
                    } label: {
                        BookCard(book: current, size: .hero).frame(height: 320)
                    }
                    .buttonStyle(.plain)
                    upNext
                } else if model.library.books.isEmpty {
                    EmptyShelf(add: add)
                } else {
                    Text("You have finished every book on your shelf. Add another one to keep going.")
                        .font(.subheadline)
                        .foregroundStyle(Palette.muted)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 110)
        }
    }

    @ViewBuilder private var upNext: some View {
        let books = model.library.upNext
        if !books.isEmpty {
            Text("Up next").font(.heading(20)).padding(.top, 22).padding(.bottom, 10)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(books) { book in
                        Button {
                            open(book)
                        } label: {
                            BookCard(book: book, size: .strip).frame(width: 156, height: 170)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
            }
            .padding(.horizontal, -18)
        }
    }
}

struct ShelfView: View {
    @Environment(AppModel.self) private var model
    @State private var filter = Library.Filter.all
    let open: (Book) -> Void
    let add: () -> Void

    private var filters: [(String, Library.Filter)] {
        [("All \(model.library.books.count)", .all), ("Reading", .reading), ("Finished", .finished),
         ("PDF", .kind(.pdf)), ("EPUB", .kind(.epub)), ("Documents", .kind(.document))]
    }

    var body: some View {
        let books = model.library.shelf(filter)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Shelf").font(.heading(34)).kerning(-1)
                if model.library.books.isEmpty {
                    EmptyShelf(add: add)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(filters, id: \.1) { item in
                                Chip(title: item.0, selected: filter == item.1) { filter = item.1 }
                            }
                        }
                        .padding(.horizontal, 18)
                    }
                    .padding(.horizontal, -18)
                    .padding(.vertical, 14)

                    if books.isEmpty {
                        Text("Nothing here yet.").font(.subheadline).foregroundStyle(Palette.muted).padding(.top, 30).frame(maxWidth: .infinity)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                        ForEach(books) { book in
                            Button {
                                open(book)
                            } label: {
                                BookCard(book: book).frame(height: 230)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Remove from shelf", systemImage: "trash", role: .destructive) { model.remove(book) }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 110)
        }
    }
}
