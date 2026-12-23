import FolioCore
import Foundation
import Observation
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
