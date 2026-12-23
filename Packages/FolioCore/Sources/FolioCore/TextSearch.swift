import Foundation

public enum TextSearch {
    public struct Hit: Equatable, Sendable, Identifiable {
        public var id: Int
        public var unit: Int
        public var snippet: String

        public init(id: Int, unit: Int, snippet: String) {
            self.id = id
            self.unit = unit
            self.snippet = snippet
        }
    }

    /// The words a reader sees in a chapter file, without markup.
    public static func plainText(html: String) -> String {
        var text = html.replacingOccurrences(of: "<(script|style|head)[^>]*>[\\s\\S]*?</\\1>", with: " ", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        for (entity, character) in [("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'")] {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Each place `query` appears, with a few words around it.
    public static func snippets(in text: String, query: String, limit: Int) -> [String] {
        let wanted = query.trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty else { return [] }
        var found: [String] = []
        var from = text.startIndex
        while found.count < limit, let range = text.range(of: wanted, options: [.caseInsensitive, .diacriticInsensitive], range: from..<text.endIndex) {
            let lower = text.index(range.lowerBound, offsetBy: -40, limitedBy: text.startIndex) ?? text.startIndex
            let upper = text.index(range.upperBound, offsetBy: 60, limitedBy: text.endIndex) ?? text.endIndex
            found.append(String(text[lower..<upper]))
            from = range.upperBound
        }
        return found
    }
}
