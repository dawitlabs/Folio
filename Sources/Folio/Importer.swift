import FolioCore
import Foundation
import PDFKit
import QuickLookThumbnailing
import UIKit
import UniformTypeIdentifiers
import ZIPFoundation

nonisolated enum Importer {
    enum Failure: Error {
        case unreadable
    }

    static let coverName = "cover.jpg"
    static let unpackedName = "epub"
    static let types: [UTType] = [.pdf, .epub, .rtf, .plainText, .commaSeparatedText,
                                  UTType("org.openxmlformats.wordprocessingml.document"), UTType("com.microsoft.word.doc"),
                                  UTType("org.openxmlformats.spreadsheetml.sheet"), UTType("com.microsoft.excel.xls"),
                                  UTType("org.openxmlformats.presentationml.presentation"), UTType("com.microsoft.powerpoint.ppt")].compactMap { $0 }

    /// The author field of a highlight inside a PDF, so the mark can be found again and removed.
    static func markName(_ id: UUID) -> String {
        "folio:\(id.uuidString)"
    }

    static func pdf(from parts: [(document: PDFDocument, pages: [Int])]) -> PDFDocument {
        let result = PDFDocument()
        for part in parts {
            for index in part.pages {
                if let page = part.document.page(at: index)?.copy() as? PDFPage {
                    result.insert(page, at: result.pageCount)
                }
            }
        }
        return result
    }

    static func cover(of document: PDFDocument) -> UIImage? {
        document.page(at: 0)?.thumbnail(of: CGSize(width: 600, height: 800), for: .mediaBox)
    }

    @concurrent
    static func search(_ query: String, spine: [String], in unpacked: URL) async -> [TextSearch.Hit] {
        var hits: [TextSearch.Hit] = []
        for (unit, path) in spine.enumerated() where hits.count < 200 {
            guard let data = try? Data(contentsOf: unpacked.appending(path: path)) else { continue }
            let text = TextSearch.plainText(html: String(decoding: data, as: UTF8.self))
            for snippet in TextSearch.snippets(in: text, query: query, limit: 20) {
                hits.append(TextSearch.Hit(id: hits.count, unit: unit, snippet: snippet))
            }
        }
        return hits
    }

    static func directory(for id: UUID, in folder: URL) -> URL {
        folder.appending(path: "books", directoryHint: .isDirectory).appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    /// Copies the file into the app and reads what the shelf needs from it. Runs off the main thread: a big book takes seconds.
    @concurrent
    static func prepare(from source: URL, in folder: URL) async throws -> Book {
        let id = UUID()
        let home = directory(for: id, in: folder)
        let files = FileManager.default
        try files.createDirectory(at: home, withIntermediateDirectories: true)
        do {
            let ext = source.pathExtension.lowercased()
            let original = source.lastPathComponent.replacingOccurrences(of: "/", with: "-")
            let fileName = original == unpackedName || original == coverName || original.isEmpty ? "book-\(original)" : original
            let copy = home.appending(path: fileName)
            try files.copyItem(at: source, to: copy)
            let fallbackTitle = source.deletingPathExtension().lastPathComponent

            var book: Book
            var cover: UIImage?
            switch ext {
            case "pdf":
                guard let document = PDFDocument(url: copy), document.pageCount > 0 else { throw Failure.unreadable }
                let attributes = document.documentAttributes ?? [:]
                let title = (attributes[PDFDocumentAttribute.titleAttribute] as? String) ?? ""
                let author = (attributes[PDFDocumentAttribute.authorAttribute] as? String) ?? ""
                book = Book(id: id, title: title.isEmpty ? fallbackTitle : title, author: author, kind: .pdf, fileName: fileName,
                            units: document.pageCount, contents: outline(of: document), addedAt: .now)
                cover = Importer.cover(of: document)
            case "epub":
                let unpacked = home.appending(path: unpackedName, directoryHint: .isDirectory)
                try files.unzipItem(at: copy, to: unpacked)
                let package = try EPUB.parse { path in try? Data(contentsOf: unpacked.appending(path: path)) }
                book = Book(id: id, title: package.title.isEmpty ? fallbackTitle : package.title, author: package.author, kind: .epub, fileName: fileName,
                            units: package.spine.count, spine: package.spine, contents: package.contents, addedAt: .now)
                if let path = package.coverPath, let data = try? Data(contentsOf: unpacked.appending(path: path)) {
                    cover = UIImage(data: data)
                }
            default:
                book = Book(id: id, title: fallbackTitle, kind: .document, fileName: fileName, addedAt: .now)
                let request = QLThumbnailGenerator.Request(fileAt: copy, size: CGSize(width: 300, height: 400), scale: 2, representationTypes: .thumbnail)
                cover = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).uiImage
            }

            if let cover, let tint = save(cover: cover, in: home) {
                book.hasCover = true
                book.tint = tint
            }
            return book
        } catch {
            try? files.removeItem(at: home)
            throw error
        }
    }

    /// Writes the cover picture and returns its average colour.
    static func save(cover: UIImage, in home: URL) -> [Double]? {
        guard let data = cover.jpegData(compressionQuality: 0.85), let pixels = cover.cgImage else { return nil }
        guard (try? data.write(to: home.appending(path: coverName))) != nil else { return nil }
        return average(of: pixels)
    }

    private static func outline(of document: PDFDocument) -> [Chapter] {
        guard let root = document.outlineRoot else { return [] }
        var chapters: [Chapter] = []
        var seen = Set<Int>()
        func walk(_ node: PDFOutline) {
            for index in 0..<node.numberOfChildren {
                guard let child = node.child(at: index) else { continue }
                if let label = child.label, let page = child.destination?.page {
                    let number = document.index(for: page)
                    if seen.insert(number).inserted { chapters.append(Chapter(title: label, path: String(number))) }
                }
                walk(child)
            }
        }
        walk(root)
        return chapters
    }

    private static func average(of image: CGImage) -> [Double] {
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.interpolationQuality = .medium
        context?.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return pixel.prefix(3).map { Double($0) / 255 }
    }
}
