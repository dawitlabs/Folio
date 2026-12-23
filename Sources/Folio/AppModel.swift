import FolioCore
import Foundation
import Observation
import PDFKit
import UIKit

@Observable
final class AppModel {
    private struct Saved: Codable {
        var library: Library
        var style: ReaderStyle
    }

    let folder: URL
    var library = Library()
    var style = ReaderStyle() {
        didSet { if style != oldValue { save() } }
    }
    var importing = false
    var importFailures = 0

    @ObservationIgnored private var covers: [UUID: UIImage] = [:]

    init(folder: URL) {
        self.folder = folder
        guard let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        library = saved.library
        style = saved.style
    }

    private var file: URL { folder.appending(path: "library.json") }

    func save() {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(Saved(library: library, style: style)).write(to: file, options: .atomic)
        } catch {
            assertionFailure("could not save the library: \(error)")
        }
    }

    func book(_ id: UUID) -> Book? {
        library.books.first { $0.id == id }
    }

    func directory(of book: Book) -> URL {
        Importer.directory(for: book.id, in: folder)
    }

    func fileURL(of book: Book) -> URL {
        directory(of: book).appending(path: book.fileName)
    }

    func cover(of book: Book) -> UIImage? {
        guard book.hasCover else { return nil }
        if let cached = covers[book.id] { return cached }
        let image = UIImage(contentsOfFile: directory(of: book).appending(path: Importer.coverName).path(percentEncoded: false))
        covers[book.id] = image
        return image
    }

    func add(_ urls: [URL]) async {
        importing = true
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            do {
                let book = try await Importer.prepare(from: url, in: folder)
                library.books.append(book)
            } catch {
                importFailures += 1
            }
            if scoped { url.stopAccessingSecurityScopedResource() }
            // A file shared from another app is handed over as a copy in Inbox, which nothing else cleans up.
            if url.deletingLastPathComponent().lastPathComponent == "Inbox" { try? FileManager.default.removeItem(at: url) }
        }
        importing = false
        save()
    }

    func remove(_ book: Book) {
        library.books.removeAll { $0.id == book.id }
        covers[book.id] = nil
        try? FileManager.default.removeItem(at: directory(of: book))
        save()
    }

    func move(_ id: UUID, unit: Int, offset: Double) {
        library.move(id, unit: unit, offset: offset, now: .now)
    }

    func update(_ id: UUID, _ change: (inout Book) -> Void) {
        guard let index = library.books.firstIndex(where: { $0.id == id }) else { return }
        change(&library.books[index])
        save()
    }

    /// Adds a PDF made inside the app: a scan, a merge or a cut of another book.
    func addPDF(_ document: PDFDocument, named name: String) async {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let safe = name.replacingOccurrences(of: "/", with: "-")
        let file = folder.appending(path: "\(safe).pdf")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard document.pageCount > 0, document.write(to: file) else { throw Importer.Failure.unreadable }
            await add([file])
        } catch {
            importFailures += 1
        }
        try? FileManager.default.removeItem(at: folder)
    }

    /// Rewrites a PDF with its pages in a new order; pages left out of `order` are deleted. Returns false when nothing was changed.
    func replacePages(of book: Book, order: [Int]) -> Bool {
        let file = fileURL(of: book)
        guard !order.isEmpty, let old = PDFDocument(url: file) else { return false }
        let new = Importer.pdf(from: [(old, order)])
        let draft = file.appendingPathExtension("draft")
        guard new.pageCount == order.count, new.write(to: draft) else { return false }
        do {
            _ = try FileManager.default.replaceItemAt(file, withItemAt: draft)
        } catch {
            try? FileManager.default.removeItem(at: draft)
            return false
        }
        let tint = Importer.cover(of: new).flatMap { Importer.save(cover: $0, in: directory(of: book)) }
        covers[book.id] = nil
        update(book.id) { changed in
            changed.units = order.count
            changed.unit = order.firstIndex(of: changed.unit) ?? 0
            changed.offset = 0
            changed.contents = []
            changed.highlights = changed.highlights.compactMap { mark in
                guard let moved = order.firstIndex(of: mark.unit) else { return nil }
                var kept = mark
                kept.unit = moved
                return kept
            }
            changed.bookmarks = changed.bookmarks.compactMap { mark in
                guard let moved = order.firstIndex(of: mark.unit) else { return nil }
                var kept = mark
                kept.unit = moved
                kept.label = "Page \(moved + 1)"
                return kept
            }
            if let tint { changed.tint = tint }
        }
        return true
    }

    func removeHighlight(_ highlight: Highlight, from book: Book) {
        if book.kind == .pdf {
            let file = fileURL(of: book)
            if let document = PDFDocument(url: file), let page = document.page(at: highlight.unit) {
                let name = Importer.markName(highlight.id)
                let marks = page.annotations.filter { $0.userName == name }
                for mark in marks { page.removeAnnotation(mark) }
                if !marks.isEmpty {
                    let draft = file.appendingPathExtension("draft")
                    if document.write(to: draft) { _ = try? FileManager.default.replaceItemAt(file, withItemAt: draft) }
                }
            }
        }
        update(book.id) { $0.highlights.removeAll { $0.id == highlight.id } }
    }

    func addBookmark(to id: UUID, label: String) {
        guard let index = library.books.firstIndex(where: { $0.id == id }) else { return }
        let book = library.books[index]
        library.books[index].bookmarks.insert(Bookmark(unit: book.unit, offset: book.offset, label: label), at: 0)
        save()
    }

    func removeBookmark(_ bookmark: Bookmark, from id: UUID) {
        guard let index = library.books.firstIndex(where: { $0.id == id }) else { return }
        library.books[index].bookmarks.removeAll { $0.id == bookmark.id }
        save()
    }
}
