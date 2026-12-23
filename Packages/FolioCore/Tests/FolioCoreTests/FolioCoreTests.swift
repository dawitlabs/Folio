import Foundation
import Testing
@testable import FolioCore

private func book(_ files: [String: String]) -> (String) -> Data? {
    { files[$0].map { Data($0.utf8) } }
}

private let container = """
<?xml version="1.0"?><container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">
<rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>
"""

@Suite struct EPUBTests {
    @Test func readsAnEPUB3WithANavDocument() throws {
        let opf = """
        <package xmlns="http://www.idpf.org/2007/opf" xmlns:dc="http://purl.org/dc/elements/1.1/" version="3.0">
        <metadata><dc:title> Walden </dc:title><dc:creator>Henry David Thoreau</dc:creator></metadata>
        <manifest>
          <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
          <item id="c1" href="text/ch%201.xhtml" media-type="application/xhtml+xml"/>
          <item id="c2" href="text/ch2.xhtml" media-type="application/xhtml+xml"/>
          <item id="art" href="images/cover.jpg" media-type="image/jpeg" properties="cover-image"/>
        </manifest>
        <spine><itemref idref="c1"/><itemref idref="c2"/></spine></package>
        """
        let nav = """
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>
        <nav epub:type="toc"><ol><li><a href="text/ch%201.xhtml">Economy</a></li>
        <li><a href="text/ch2.xhtml#top">Where I  Lived</a></li><li><a href="text/ch2.xhtml#mid">Same file again</a></li></ol></nav>
        <nav epub:type="landmarks"><ol><li><a href="text/ch2.xhtml">Start</a></li></ol></nav></body></html>
        """
        let parsed = try EPUB.parse(read: book(["META-INF/container.xml": container, "OEBPS/content.opf": opf, "OEBPS/nav.xhtml": nav]))

        #expect(parsed.title == "Walden")
        #expect(parsed.author == "Henry David Thoreau")
        #expect(parsed.coverPath == "OEBPS/images/cover.jpg")
        #expect(parsed.spine == ["OEBPS/text/ch 1.xhtml", "OEBPS/text/ch2.xhtml"])
        #expect(parsed.contents == [Chapter(title: "Economy", path: "OEBPS/text/ch 1.xhtml"), Chapter(title: "Where I Lived", path: "OEBPS/text/ch2.xhtml")])
    }

    @Test func fallsBackToTheNCXAndTheOldCoverTag() throws {
        let opf = """
        <package xmlns="http://www.idpf.org/2007/opf" xmlns:dc="http://purl.org/dc/elements/1.1/" version="2.0">
        <metadata><dc:title>Old Book</dc:title><meta name="cover" content="img"/></metadata>
        <manifest><item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
        <item id="a" href="a.html" media-type="application/xhtml+xml"/><item id="img" href="../art/c.png" media-type="image/png"/></manifest>
        <spine toc="ncx"><itemref idref="a"/></spine></package>
        """
        let ncx = """
        <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/"><docTitle><text>Ignored</text></docTitle><navMap>
        <navPoint id="p1"><navLabel><text>Part One</text></navLabel><content src="a.html"/></navPoint></navMap></ncx>
        """
        let parsed = try EPUB.parse(read: book(["META-INF/container.xml": container, "OEBPS/content.opf": opf, "OEBPS/toc.ncx": ncx]))

        #expect(parsed.coverPath == "art/c.png")
        #expect(parsed.contents == [Chapter(title: "Part One", path: "OEBPS/a.html")])
    }

    @Test func refusesABookWithNoReadingOrder() {
        let opf = "<package><metadata/><manifest/><spine/></package>"
        #expect(throws: EPUBError.missing("spine")) {
            try EPUB.parse(read: book(["META-INF/container.xml": container, "OEBPS/content.opf": opf]))
        }
        #expect(throws: EPUBError.self) { try EPUB.parse(read: book([:])) }
    }
}

@Suite struct LibraryTests {
    let day = Date(timeIntervalSince1970: 1_000_000)

    @Test func continuesTheBookOpenedLastAndSkipsFinishedOnes() {
        var old = Book(title: "Old", kind: .epub, fileName: "a", units: 10, addedAt: day)
        old.openedAt = day.addingTimeInterval(50)
        var done = Book(title: "Done", kind: .pdf, fileName: "b", units: 4, addedAt: day)
        done.openedAt = day.addingTimeInterval(500)
        done.unit = 3
        done.offset = 1
        let fresh = Book(title: "Fresh", kind: .document, fileName: "c", addedAt: day.addingTimeInterval(100))
        let library = Library(books: [old, done, fresh])

        #expect(done.finished)
        #expect(library.current?.title == "Fresh")
        #expect(library.upNext.map(\.title) == ["Old"])
        #expect(library.shelf(.finished).map(\.title) == ["Done"])
        #expect(library.shelf(.reading).map(\.title) == ["Old"])
        #expect(library.shelf(.kind(.document)).map(\.title) == ["Fresh"])
    }

    @Test func movingKeepsThePlaceInsideTheBook() {
        var library = Library(books: [Book(title: "A", kind: .epub, fileName: "a", units: 4, addedAt: day)])
        let id = library.books[0].id
        library.move(id, unit: 9, offset: 3, now: day)

        #expect(library.books[0].unit == 3)
        #expect(library.books[0].offset == 1)
        #expect(library.books[0].finished)

        library.move(id, unit: 1, offset: 0.36, now: day)
        #expect(library.books[0].status == "34% read")
    }

    @Test func aShelfSavedByTheFirstBuildStillOpens() throws {
        let old = """
        {"books":[{"id":"6F1B1C3E-0000-4000-8000-000000000001","title":"Kept","author":"","kind":"pdf","fileName":"book.pdf","hasCover":true,
        "tint":[0.1,0.2,0.3],"units":366,"spine":[],"contents":[],"unit":4,"offset":0,"addedAt":1000,"bookmarks":[]}]}
        """
        let library = try JSONDecoder().decode(Library.self, from: Data(old.utf8))

        #expect(library.books.first?.title == "Kept")
        #expect(library.books.first?.unit == 4)
        #expect(library.books.first?.starred == false)
        #expect(library.books.first?.tag == "PDF")
    }

    @Test func theShelfSearchesSortsAndGroups() {
        var a = Book(title: "Zebra", author: "Ann", kind: .pdf, fileName: "z.pdf", addedAt: day)
        a.starred = true
        a.collection = "Work"
        let b = Book(title: "apple", kind: .document, fileName: "sheet.xlsx", addedAt: day.addingTimeInterval(9))
        let library = Library(books: [a, b])

        #expect(library.shelf(.all, sort: .title).map(\.title) == ["apple", "Zebra"])
        #expect(library.shelf(.all, search: "ann").map(\.title) == ["Zebra"])
        #expect(library.shelf(.starred).map(\.title) == ["Zebra"])
        #expect(library.shelf(.collection("Work")).map(\.title) == ["Zebra"])
        #expect(library.collections == ["Work"])
        #expect(b.tag == "XLSX")
    }

    @Test func searchFindsWordsInsideAChapter() {
        let text = TextSearch.plainText(html: "<html><head><style>p{color:red}</style></head><body><p>I lived <b>alone</b>,&nbsp;in the woods.</p></body></html>")
        #expect(text == "I lived alone , in the woods.")
        #expect(TextSearch.snippets(in: text, query: "ALONE", limit: 5) == [text])
        #expect(TextSearch.snippets(in: "a a a a", query: "a", limit: 2).count == 2)
        #expect(TextSearch.snippets(in: text, query: "  ", limit: 5).isEmpty)
    }

    @Test func coverlessBooksGetASteadyColour() {
        #expect(Tone.fallback(for: "Walden") == Tone.fallback(for: "Walden"))
        #expect(Tone.fallback(for: "Walden").allSatisfy { (0...1).contains($0) })
        #expect(Tone.hex([1, 0, 0.5]) == "#FF0080")
    }
}

@Suite struct ReaderStyleTests {
    @Test func theStylesheetCarriesTheChosenSettings() {
        var style = ReaderStyle()
        style.size = 22
        style.page = .night
        style.face = .mono
        let css = style.css(accent: "#AA5500")

        #expect(css.contains("font-size: 22px"))
        #expect(css.contains("background: #0C0C0D"))
        #expect(css.contains("ui-monospace"))
        #expect(css.contains("#AA5500"))
    }
}
