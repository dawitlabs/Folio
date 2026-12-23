import FolioCore
import PDFKit
import SwiftUI
import VisionKit

struct OpenBook: Identifiable {
    let id: UUID
    var find = ""
}

struct RootView: View {
    enum Tab: String, CaseIterable {
        case home = "Home", shelf = "Shelf", notes = "Notes"
    }

    @Environment(AppModel.self) private var model
    @State private var tab = Tab.home
    @State private var picking = false
    @State private var scanning = false
    @State private var reading: OpenBook?

    var body: some View {
        @Bindable var model = model
        ZStack(alignment: .bottom) {
            Group {
                switch tab {
                case .home: HomeView(open: open, add: { picking = true })
                case .shelf: ShelfView(open: open, add: { picking = true })
                case .notes: NotesView(open: open)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            dock
        }
        .background(Palette.paper)
        .tint(Palette.ink)
        .fileImporter(isPresented: $picking, allowedContentTypes: Importer.types, allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task { await model.add(urls) }
        }
        .fullScreenCover(isPresented: $scanning) {
            ScannerView { pages in
                scanning = false
                save(scan: pages)
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(item: $reading, onDismiss: model.save) { open in
            ReaderView(bookID: open.id, find: open.find)
        }
        .alert("Could not open that file", isPresented: Binding(get: { model.importFailures > 0 }, set: { if !$0 { model.importFailures = 0 } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Folio reads PDF, EPUB, Word, Excel, PowerPoint, RTF and text files that are not copy-protected.")
        }
    }

    private func open(_ book: Book) {
        reading = OpenBook(id: book.id)
    }

    private func open(_ book: Book, at highlight: Highlight) {
        model.move(book.id, unit: highlight.unit, offset: 0)
        reading = OpenBook(id: book.id, find: book.kind == .epub ? String(highlight.text.prefix(40)) : "")
    }

    private func save(scan pages: [UIImage]) {
        guard !pages.isEmpty else { return }
        let document = PDFDocument()
        for image in pages {
            if let page = PDFPage(image: image) { document.insert(page, at: document.pageCount) }
        }
        let name = "Scan \(Date.now.formatted(date: .abbreviated, time: .shortened))"
        Task { await model.addPDF(document, named: name.replacingOccurrences(of: ":", with: ".")) }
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

            if model.importing {
                ProgressView().frame(width: 52, height: 52).background(.regularMaterial, in: Circle()).accessibilityLabel("Adding books")
            } else {
                Menu {
                    Button("Add files", systemImage: "folder") { picking = true }
                    if VNDocumentCameraViewController.isSupported {
                        Button("Scan paper", systemImage: "doc.viewfinder") { scanning = true }
                    }
                } label: {
                    RoundIcon(symbol: "plus", glass: true, size: 52)
                }
                .accessibilityLabel("Add a book")
            }
        }
        .frame(maxWidth: 440)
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
            Text("Add a PDF, EPUB or Office file from your iPhone, or share one to Folio from another app.")
                .font(.subheadline)
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
            Button(action: add) {
                SolidLabel(title: "Add a book")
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
    private struct FilterChoice: Identifiable {
        let title: String
        let filter: Library.Filter
        var id: Library.Filter { filter }
    }

    @Environment(AppModel.self) private var model
    @State private var filter = Library.Filter.all
    @State private var sort = Library.Sort.added
    @State private var search = ""
    @State private var merging: Book?
    @State private var naming: Book?
    @State private var newName = ""
    let open: (Book) -> Void
    let add: () -> Void

    private var choices: [FilterChoice] {
        var all = [FilterChoice(title: "All \(model.library.books.count)", filter: .all),
                   FilterChoice(title: "Starred", filter: .starred),
                   FilterChoice(title: "Reading", filter: .reading),
                   FilterChoice(title: "Finished", filter: .finished)]
        for name in model.library.collections { all.append(FilterChoice(title: name, filter: .collection(name))) }
        all.append(FilterChoice(title: "PDF", filter: .kind(.pdf)))
        all.append(FilterChoice(title: "EPUB", filter: .kind(.epub)))
        all.append(FilterChoice(title: "Documents", filter: .kind(.document)))
        return all
    }

    var body: some View {
        let books = model.library.shelf(filter, search: search, sort: sort)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Shelf").font(.heading(34)).kerning(-1)
                    Spacer()
                    Menu {
                        Picker("Sort by", selection: $sort) {
                            ForEach(Library.Sort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                    } label: {
                        RoundIcon(symbol: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort the shelf")
                }
                if model.library.books.isEmpty {
                    EmptyShelf(add: add)
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Palette.muted)
                        TextField("Search your books", text: $search).autocorrectionDisabled()
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(Palette.chip, in: Capsule())
                    .padding(.top, 12)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(choices) { choice in
                                Chip(title: choice.title, selected: filter == choice.filter) { filter = choice.filter }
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
                            .contextMenu { actions(for: book) }
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 110)
        }
        .scrollDismissesKeyboard(.immediately)
        .sheet(item: $merging) { book in
            MergeSheet(book: book).presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        }
        .alert("New collection", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField("Name", text: $newName)
            Button("Create") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                if let naming, !name.isEmpty { model.update(naming.id) { $0.collection = name } }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder private func actions(for book: Book) -> some View {
        Button(book.starred ? "Remove star" : "Star", systemImage: book.starred ? "star.slash" : "star") {
            model.update(book.id) { $0.starred.toggle() }
        }
        Menu("Collection", systemImage: "folder") {
            ForEach(model.library.collections, id: \.self) { name in
                Button(name, systemImage: book.collection == name ? "checkmark" : "folder") {
                    model.update(book.id) { $0.collection = name }
                }
            }
            Button("New collection", systemImage: "folder.badge.plus") {
                newName = ""
                naming = book
            }
            if book.collection != nil {
                Button("Take out of collection", systemImage: "folder.badge.minus") {
                    model.update(book.id) { $0.collection = nil }
                }
            }
        }
        if book.kind == .pdf {
            Button("Merge with another PDF", systemImage: "plus.rectangle.on.rectangle") { merging = book }
        }
        ShareLink(item: model.fileURL(of: book)) {
            Label("Share or print", systemImage: "square.and.arrow.up")
        }
        Button("Remove from shelf", systemImage: "trash", role: .destructive) {
            if case .collection(let name) = filter, book.collection == name, model.library.shelf(filter).count == 1 { filter = .all }
            model.remove(book)
        }
    }
}
