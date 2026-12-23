import Foundation

public enum BookKind: String, Codable, Sendable, CaseIterable {
    case pdf, epub, document

    public var label: String {
        switch self {
        case .pdf: "PDF"
        case .epub: "EPUB"
        case .document: "DOC"
        }
    }
}

public struct Highlight: Codable, Equatable, Sendable, Identifiable {
    public var id = UUID()
    public var unit: Int
    public var text: String
    public var note = ""
    /// Where the words sit in an EPUB chapter's text. A PDF keeps the mark inside its own file instead.
    public var start: Int?
    public var length: Int?

    public init(unit: Int, text: String, start: Int? = nil, length: Int? = nil) {
        self.unit = unit
        self.text = text
        self.start = start
        self.length = length
    }
}

public struct Bookmark: Codable, Equatable, Sendable, Identifiable {
    public var id = UUID()
    public var unit: Int
    public var offset: Double
    public var label: String

    public init(unit: Int, offset: Double, label: String) {
        self.unit = unit
        self.offset = offset
        self.label = label
    }
}

/// A unit is a chapter file in an EPUB and a page in a PDF. Other documents have none.
public struct Book: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var author: String
    public var kind: BookKind
    public var fileName: String
    public var hasCover: Bool
    /// The cover's average colour, red green blue from 0 to 1.
    public var tint: [Double]
    public var units: Int
    public var spine: [String]
    public var contents: [Chapter]
    public var unit = 0
    public var offset = 0.0
    public var addedAt: Date
    public var openedAt: Date?
    public var bookmarks: [Bookmark] = []
    public var highlights: [Highlight] = []
    public var starred = false
    public var collection: String?

    /// Fields added after 0.1.0 are read only when present, so a shelf saved by an older build still opens.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        title = try values.decode(String.self, forKey: .title)
        author = try values.decode(String.self, forKey: .author)
        kind = try values.decode(BookKind.self, forKey: .kind)
        fileName = try values.decode(String.self, forKey: .fileName)
        hasCover = try values.decode(Bool.self, forKey: .hasCover)
        tint = try values.decode([Double].self, forKey: .tint)
        units = try values.decode(Int.self, forKey: .units)
        spine = try values.decode([String].self, forKey: .spine)
        contents = try values.decode([Chapter].self, forKey: .contents)
        unit = try values.decode(Int.self, forKey: .unit)
        offset = try values.decode(Double.self, forKey: .offset)
        addedAt = try values.decode(Date.self, forKey: .addedAt)
        openedAt = try values.decodeIfPresent(Date.self, forKey: .openedAt)
        bookmarks = try values.decode([Bookmark].self, forKey: .bookmarks)
        highlights = try values.decodeIfPresent([Highlight].self, forKey: .highlights) ?? []
        starred = try values.decodeIfPresent(Bool.self, forKey: .starred) ?? false
        collection = try values.decodeIfPresent(String.self, forKey: .collection)
    }

    public init(id: UUID = UUID(), title: String, author: String = "", kind: BookKind, fileName: String, hasCover: Bool = false, tint: [Double]? = nil, units: Int = 0, spine: [String] = [], contents: [Chapter] = [], addedAt: Date) {
        self.id = id
        self.title = title
        self.author = author
        self.kind = kind
        self.fileName = fileName
        self.hasCover = hasCover
        self.tint = tint ?? Tone.fallback(for: title)
        self.units = units
        self.spine = spine
        self.contents = contents
        self.addedAt = addedAt
    }

    public var progress: Double {
        units > 0 ? min(1, max(0, (Double(unit) + offset) / Double(units))) : 0
    }

    public var finished: Bool { progress >= 0.995 }
    public var started: Bool { openedAt != nil }

    public var status: String {
        if finished { return "Finished" }
        if units == 0 { return started ? "Opened" : "Not started" }
        let percent = Int((progress * 100).rounded())
        return started && percent > 0 ? "\(percent)% read" : (started ? "Just started" : "Not started")
    }

    public var cardTone: [Double] { Tone.card(tint) }

    /// The file type shown on a card, such as PDF or XLSX.
    public var tag: String {
        let ext = fileName.split(separator: ".").last.map(String.init) ?? ""
        return fileName.contains(".") && !ext.isEmpty && ext.count <= 5 ? ext.uppercased() : kind.label
    }
}

public struct Library: Codable, Equatable, Sendable {
    public enum Filter: Hashable, Sendable {
        case all, reading, finished, starred, kind(BookKind), collection(String)
    }

    public enum Sort: String, CaseIterable, Sendable {
        case added = "Date added", recent = "Last opened", title = "Title"
    }

    public var books: [Book] = []

    public init(books: [Book] = []) {
        self.books = books
    }

    private var byRecency: [Book] {
        books.filter { !$0.finished }.sorted { ($0.openedAt ?? $0.addedAt) > ($1.openedAt ?? $1.addedAt) }
    }

    public var current: Book? { byRecency.first }
    public var upNext: [Book] { Array(byRecency.dropFirst()) }

    public var collections: [String] {
        Set(books.compactMap(\.collection)).sorted()
    }

    public func shelf(_ filter: Filter, search: String = "", sort: Sort = .added) -> [Book] {
        let wanted = search.trimmingCharacters(in: .whitespaces)
        let matching = books.filter { book in
            let inFilter = switch filter {
            case .all: true
            case .reading: book.started && !book.finished
            case .finished: book.finished
            case .starred: book.starred
            case .kind(let kind): book.kind == kind
            case .collection(let name): book.collection == name
            }
            let inSearch = wanted.isEmpty || book.title.localizedCaseInsensitiveContains(wanted) || book.author.localizedCaseInsensitiveContains(wanted)
            return inFilter && inSearch
        }
        return matching.sorted { first, second in
            switch sort {
            case .added: first.addedAt > second.addedAt
            case .recent: (first.openedAt ?? first.addedAt) > (second.openedAt ?? second.addedAt)
            case .title: first.title.localizedCaseInsensitiveCompare(second.title) == .orderedAscending
            }
        }
    }

    public mutating func move(_ id: UUID, unit: Int, offset: Double, now: Date) {
        guard let index = books.firstIndex(where: { $0.id == id }) else { return }
        let last = max(0, books[index].units - 1)
        books[index].unit = min(max(0, unit), last)
        books[index].offset = min(1, max(0, offset))
        books[index].openedAt = now
    }
}

public enum Tone {
    public static func card(_ tint: [Double]) -> [Double] {
        tint.map { $0 * 0.52 }
    }

    /// A steady colour for a book with no cover, picked from its title.
    public static func fallback(for title: String) -> [Double] {
        let hue = Double(title.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 360 })
        let saturation = 0.42, brightness = 0.72
        let chroma = brightness * saturation
        let x = chroma * (1 - abs((hue / 60).truncatingRemainder(dividingBy: 2) - 1))
        let m = brightness - chroma
        let (r, g, b): (Double, Double, Double) = switch Int(hue / 60) {
        case 0: (chroma, x, 0)
        case 1: (x, chroma, 0)
        case 2: (0, chroma, x)
        case 3: (0, x, chroma)
        case 4: (x, 0, chroma)
        default: (chroma, 0, x)
        }
        return [r + m, g + m, b + m]
    }

    public static func hex(_ rgb: [Double]) -> String {
        "#" + rgb.prefix(3).map { String(format: "%02X", Int((min(1, max(0, $0)) * 255).rounded())) }.joined()
    }
}
