import Foundation

/// Turns a pattern like `{YYYY}/{MM}/{DD} {shoot}` into folder names.
public struct PathTemplate: Codable, Hashable, Sendable {
    public var pattern: String

    public static let defaultPattern = "{YYYY}/{MM}/{DD} {shoot}"

    public static let tokens: [(token: String, label: String)] = [
        ("{YYYY}", "Jaar"), ("{YY}", "Jaar (kort)"), ("{MM}", "Maand"), ("{MMM}", "Maand (kort)"),
        ("{MMMM}", "Maandnaam"), ("{DD}", "Dag"), ("{shoot}", "Shootnaam"), ("{card}", "Kaart"),
        ("{camera}", "Camera")
    ]

    public struct Context: Sendable {
        public var date: Date
        public var shoot: String
        public var card: String
        public var camera: String
        public var locale: Locale

        public init(date: Date, shoot: String, card: String = "", camera: String = "", locale: Locale = .current) {
            self.date = date
            self.shoot = shoot
            self.card = card
            self.camera = camera
            self.locale = locale
        }
    }

    public init(pattern: String = PathTemplate.defaultPattern) {
        self.pattern = pattern
    }

    /// Returns the rendered folder components, each one safe to use as a folder name.
    public func components(for ctx: Context) -> [String] {
        let cal = Calendar(identifier: .gregorian)
        let c = cal.dateComponents([.year, .month, .day], from: ctx.date)
        let monthFormatter = DateFormatter()
        monthFormatter.locale = ctx.locale

        func month(_ format: String) -> String {
            monthFormatter.dateFormat = format
            return monthFormatter.string(from: ctx.date)
        }

        let values: [String: String] = [
            "{YYYY}": String(format: "%04d", c.year ?? 0),
            "{YY}": String(format: "%02d", (c.year ?? 0) % 100),
            "{MMMM}": month("LLLL"),
            "{MMM}": month("LLL").replacingOccurrences(of: ".", with: ""),
            "{MM}": String(format: "%02d", c.month ?? 0),
            "{DD}": String(format: "%02d", c.day ?? 0),
            "{shoot}": Self.sanitize(ctx.shoot),
            "{card}": Self.sanitize(ctx.card),
            "{camera}": Self.sanitize(ctx.camera),
        ]

        // Replace longest tokens first so {MMMM} isn't eaten by {MM}.
        var out = pattern
        for key in values.keys.sorted(by: { $0.count > $1.count }) {
            out = out.replacingOccurrences(of: key, with: values[key]!, options: .caseInsensitive)
        }

        return out.split(separator: "/", omittingEmptySubsequences: true).map { part in
            let cleaned = part
                .replacingOccurrences(of: "()", with: "")
                .replacingOccurrences(of: "  ", with: " ")
                .trimmingCharacters(in: CharacterSet(charactersIn: " ._-"))
            return cleaned.isEmpty ? "Untitled" : cleaned
        }
    }

    public func relativePath(for ctx: Context) -> String {
        components(for: ctx).joined(separator: "/")
    }

    /// Strips characters that can't live in a folder name on APFS or exFAT.
    public static func sanitize(_ s: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        let cleaned = s.unicodeScalars.map { bad.contains($0) ? "-" : String($0) }.joined()
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
    }
}
