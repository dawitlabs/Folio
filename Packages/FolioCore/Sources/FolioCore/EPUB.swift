import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

public struct Chapter: Codable, Equatable, Sendable {
    public var title: String
    public var path: String

    public init(title: String, path: String) {
        self.title = title
        self.path = path
    }
}

public struct EPUBPackage: Equatable, Sendable {
    public var title: String
    public var author: String
    public var coverPath: String?
    public var spine: [String]
    public var contents: [Chapter]
}

public enum EPUBError: Error, Equatable {
    case missing(String)
}

public enum EPUB {
    /// `read` returns the bytes of a file inside the unpacked book, by its path from the book's root.
    public static func parse(read: (String) -> Data?) throws -> EPUBPackage {
        guard let container = read("META-INF/container.xml"),
              let opfPath = elements(in: container).first(where: { $0.name == "rootfile" })?.attributes["full-path"]
        else { throw EPUBError.missing("META-INF/container.xml") }
        guard let opf = read(opfPath) else { throw EPUBError.missing(opfPath) }

        let all = elements(in: opf)
        let items = all.filter { $0.name == "item" }
        let byID = Dictionary(items.compactMap { item in item.attributes["id"].map { ($0, item) } }, uniquingKeysWith: { first, _ in first })
        func path(_ item: Element?) -> String? {
            item?.attributes["href"].map { resolve($0, against: opfPath) }
        }

        let spine = all.filter { $0.name == "itemref" }.compactMap { path(byID[$0.attributes["idref"] ?? ""]) }
        guard !spine.isEmpty else { throw EPUBError.missing("spine") }

        func text(_ name: String) -> String {
            (all.first { $0.name == name && $0.parents.last == "metadata" }?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let coverItem = items.first { ($0.attributes["properties"] ?? "").split(separator: " ").contains("cover-image") }
            ?? byID[all.first { $0.name == "meta" && $0.attributes["name"] == "cover" }?.attributes["content"] ?? ""]

        var contents: [Chapter] = []
        if let nav = path(items.first { ($0.attributes["properties"] ?? "").split(separator: " ").contains("nav") }), let data = read(nav) {
            contents = navContents(elements(in: data), file: nav)
        }
        if contents.isEmpty, let ncx = path(items.first { $0.attributes["media-type"] == "application/x-dtbncx+xml" }), let data = read(ncx) {
            contents = ncxContents(elements(in: data), file: ncx)
        }
        var seen = Set<String>()
        contents = contents.filter { spine.contains($0.path) && !$0.title.isEmpty && seen.insert($0.path).inserted }

        return EPUBPackage(title: text("title"), author: text("creator"), coverPath: path(coverItem), spine: spine, contents: contents)
    }

    /// Turns a link written inside `file` into a path from the book's root, without its `#fragment`.
    public static func resolve(_ href: String, against file: String) -> String {
        let bare = href.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        let decoded = bare.removingPercentEncoding ?? bare
        var parts = file.split(separator: "/").dropLast().map(String.init)
        for part in decoded.split(separator: "/") {
            switch part {
            case ".": continue
            case "..": if !parts.isEmpty { parts.removeLast() }
            default: parts.append(String(part))
            }
        }
        return parts.joined(separator: "/")
    }

    private static func navContents(_ all: [Element], file: String) -> [Chapter] {
        let typed = all.contains { $0.name == "nav" && $0.attributes["epub:type"] != nil }
        var inContents = !typed
        var result: [Chapter] = []
        for element in all {
            if element.name == "nav" {
                inContents = !typed || (element.attributes["epub:type"] ?? "").contains("toc")
            } else if element.name == "a", inContents, element.parents.contains("nav"), let href = element.attributes["href"] {
                result.append(Chapter(title: tidy(element.text), path: resolve(href, against: file)))
            }
        }
        return result
    }

    private static func ncxContents(_ all: [Element], file: String) -> [Chapter] {
        var result: [Chapter] = []
        var title = ""
        for element in all where element.parents.contains("navPoint") {
            if element.name == "text" {
                title = tidy(element.text)
            } else if element.name == "content", let src = element.attributes["src"] {
                result.append(Chapter(title: title, path: resolve(src, against: file)))
            }
        }
        return result
    }

    private static func tidy(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    struct Element {
        var name: String
        var attributes: [String: String]
        var text = ""
        var parents: [String]
    }

    static func elements(in data: Data) -> [Element] {
        let collector = Collector()
        let parser = XMLParser(data: data)
        parser.delegate = collector
        _ = parser.parse()
        return collector.elements
    }

    private final class Collector: NSObject, XMLParserDelegate {
        var elements: [Element] = []
        var open: [Int] = []

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
            elements.append(Element(name: local, attributes: attributeDict, parents: open.map { elements[$0].name }))
            open.append(elements.count - 1)
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            for index in open { elements[index].text += string }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            if !open.isEmpty { open.removeLast() }
        }
    }
}
