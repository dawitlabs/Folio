import Foundation

public struct ReaderStyle: Codable, Equatable, Sendable {
    public enum Page: String, Codable, CaseIterable, Sendable {
        case white, sepia, grey, night

        public var background: String {
            switch self {
            case .white: "#FFFFFF"
            case .sepia: "#EFE9DA"
            case .grey: "#38383B"
            case .night: "#0C0C0D"
            }
        }

        public var ink: String {
            switch self {
            case .white: "#1A1A1C"
            case .sepia: "#2A2620"
            case .grey: "#EEEEEE"
            case .night: "#CCCCCC"
            }
        }

        public var isDark: Bool { self == .grey || self == .night }
    }

    public enum Face: String, Codable, CaseIterable, Sendable {
        case serif, sans, mono

        public var family: String {
            switch self {
            case .serif: "'Iowan Old Style', Charter, Georgia, serif"
            case .sans: "-apple-system, 'Helvetica Neue', sans-serif"
            case .mono: "ui-monospace, Menlo, monospace"
            }
        }
    }

    public enum Spacing: String, Codable, CaseIterable, Sendable {
        case tight, normal, loose

        public var lineHeight: Double {
            switch self {
            case .tight: 1.4
            case .normal: 1.62
            case .loose: 1.9
            }
        }
    }

    public static let sizes: ClosedRange<Double> = 14...28

    public var size = 18.0
    public var page = Page.white
    public var face = Face.serif
    public var spacing = Spacing.normal

    public init() {}

    /// The stylesheet laid over a chapter. `accent` is a hex colour taken from the book's cover.
    public func css(accent: String) -> String {
        """
        html, body { background: \(page.background) !important; color: \(page.ink) !important; }
        body { font-family: \(face.family) !important; font-size: \(Int(size))px !important; line-height: \(spacing.lineHeight) !important;
          margin: 0 !important; padding: 0 22px 150px !important; -webkit-text-size-adjust: none; overflow-wrap: break-word; }
        body *:not(.folio):not(.folio-mark) { font-family: inherit !important; line-height: inherit !important; color: inherit !important; background-color: transparent !important; }
        img, svg, video { max-width: 100% !important; height: auto !important; }
        a { color: \(accent) !important; }
        mark.folio-mark { background-color: rgba(255, 204, 0, .45) !important; color: inherit !important; }
        #folio-banner { margin: 0 -22px 18px; padding: 170px 22px 0; position: relative; }
        #folio-banner.bare { padding-top: 112px; }
        #folio-art { position: absolute; top: 0; left: 0; right: 0; height: 240px; background-size: cover; background-position: center;
          -webkit-mask-image: linear-gradient(#000 40%, transparent); }
        #folio-banner p { position: relative; margin: 0; font-family: -apple-system, sans-serif !important; line-height: 1.3 !important; }
        #folio-kicker { font-size: 11px; font-weight: 700; letter-spacing: .09em; color: \(accent) !important; }
        #folio-book { font-size: 13px; opacity: .6; margin-top: 3px !important; }
        #folio-next { display: block; margin: 44px 0 0; padding: 15px; border-radius: 99px; text-align: center; text-decoration: none;
          font: 700 15px -apple-system, sans-serif !important; background-color: \(page.ink) !important; color: \(page.background) !important; }
        """
    }
}
