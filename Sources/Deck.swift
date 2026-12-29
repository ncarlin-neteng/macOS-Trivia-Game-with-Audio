import Foundation

struct Card: Equatable {
    let front: String
    let back: String
}

struct Deck: Identifiable {
    let url: URL
    let cards: [Card]
    let skipped: Int
    var id: String { url.lastPathComponent }
    var name: String { url.deletingPathExtension().lastPathComponent }
}

/// Reads Anki-style text exports: one card per line, front and back separated by a tab or semicolon.
enum DeckParser {
    static let extensions: Set<String> = ["txt", "tsv", "csv"]

    private static let entities: [(code: String, placeholder: String, value: String)] = [
        ("&nbsp;", "\u{E000}", " "), ("&lt;", "\u{E001}", "<"), ("&gt;", "\u{E002}", ">"),
        ("&quot;", "\u{E003}", "\""), ("&#39;", "\u{E004}", "'"), ("&amp;", "\u{E005}", "&"),
    ]

    static func load(_ url: URL) -> Deck? {
        guard let data = try? Data(contentsOf: url), let text = decode(data) else { return nil }
        let result = parse(text)
        return Deck(url: url, cards: result.cards, skipped: result.skipped)
    }

    static func decode(_ data: Data) -> String? {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
    }

    static func parse(_ raw: String) -> (cards: [Card], skipped: Int) {
        var text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        // Hide HTML entities first: the ";" that ends "&amp;" must not split the card.
        for e in entities { text = text.replacingOccurrences(of: e.code, with: e.placeholder) }

        // Anki writes settings such as "#separator:tab" and "#tags column:3" at the top.
        var separator: Character?
        var metadataColumns = Set<Int>()
        for line in text.split(separator: "\n") {
            guard line.hasPrefix("#") else { break }
            let parts = line.dropFirst().split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            let key = parts.first?.lowercased() ?? ""
            if key == "separator" {
                let value = parts.count > 1 ? parts[1].lowercased() : ";"
                let names: [String: Character] = ["tab": "\t", "\\t": "\t", "semicolon": ";", "comma": ",", "pipe": "|", "colon": ":", "space": " "]
                separator = names[value] ?? value.first
            } else if key.hasSuffix(" column"), parts.count > 1, let column = Int(parts[1]) {
                metadataColumns.insert(column - 1)
            }
        }
        let delimiter = separator ?? detectDelimiter(text)

        var cards: [Card] = []
        var skipped = 0
        for row in rows(Array(text), delimiter) {
            let fields = row.enumerated().filter { !metadataColumns.contains($0.offset) }.map { clean($0.element) }
            if fields.allSatisfy(\.isEmpty) { continue }
            if fields.count >= 2, !fields[0].isEmpty, !fields[1].isEmpty {
                cards.append(Card(front: fields[0], back: fields[1]))
            } else {
                skipped += 1
            }
        }
        return (cards, skipped)
    }

    private static func detectDelimiter(_ text: String) -> Character {
        let lines = text.split(separator: "\n").filter { !$0.hasPrefix("#") }
        let tabs = lines.filter { $0.contains("\t") }.count
        let semicolons = lines.filter { $0.contains(";") }.count
        return tabs > 0 && tabs * 2 >= semicolons ? "\t" : ";"
    }

    private static func rows(_ c: [Character], _ delimiter: Character) -> [[String]] {
        var rows: [[String]] = []
        var i = 0
        while i < c.count {
            if c[i] == "#" {
                while i < c.count, c[i] != "\n" { i += 1 }
                i += 1
                continue
            }
            var row: [String] = []
            while true {
                if let (field, next) = quotedField(c, i, delimiter) {
                    row.append(field)
                    i = next
                } else {
                    let start = i
                    while i < c.count, c[i] != delimiter, c[i] != "\n" { i += 1 }
                    row.append(String(c[start..<i]))
                }
                guard i < c.count, c[i] == delimiter else { break }
                i += 1
            }
            i += 1
            rows.append(row)
        }
        return rows
    }

    /// A field counts as quoted only when the closing quote ends the field, so
    /// `"To be or not to be" is from which play?` is still read literally.
    private static func quotedField(_ c: [Character], _ start: Int, _ delimiter: Character) -> (String, Int)? {
        guard start < c.count, c[start] == "\"" else { return nil }
        var i = start + 1
        var out = ""
        while i < c.count {
            if c[i] == "\"" {
                if i + 1 < c.count, c[i + 1] == "\"" {
                    out.append("\"")
                    i += 2
                    continue
                }
                let next = i + 1
                return next >= c.count || c[next] == delimiter || c[next] == "\n" ? (out, next) : nil
            }
            out.append(c[i])
            i += 1
        }
        return nil
    }

    private static func clean(_ field: String) -> String {
        var s = field
        let patterns = [
            ("\\[sound:[^\\]]*\\]", ""),
            ("(?i)<br\\s*/?>|</(div|p|li)>", " "),
            ("</?[A-Za-z][^>]*>", ""),
        ]
        for (pattern, replacement) in patterns {
            s = s.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        for e in entities { s = s.replacingOccurrences(of: e.placeholder, with: e.value) }
        return s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}
