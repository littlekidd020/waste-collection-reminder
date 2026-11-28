import Foundation

/// Search over names and search words, in the asked language and in English.
struct SearchIndex: Sendable {
    private struct Entry: Sendable {
        var id: String
        /// Folded names and search terms per language code.
        var names: [String: String]
        var terms: [String: [String]]
    }
    private let entries: [Entry]

    init(catalog: Catalog) {
        entries = catalog.file.items.map { row in
            let names = (catalog.file.text[row.name] ?? [:]).mapValues(Self.fold)
            let terms = (catalog.file.text[row.search] ?? [:]).mapValues { list in
                list.split(whereSeparator: { ",，、;；".contains($0) }).map { Self.fold(String($0)) }.filter { !$0.isEmpty }
            }
            return Entry(id: row.id, names: names, terms: terms)
        }
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Item ids, best first. Rank: the name starts with the query; a word of the name does; a search term or
    /// one of its words does; the name contains it; a search term contains it. Ties keep catalogue order.
    func search(_ text: String, language: LensLanguage) -> [String] {
        let query = Self.fold(text)
        guard !query.isEmpty else { return entries.map(\.id) }
        let codes = language == .en ? ["en"] : [language.rawValue, "en"]
        func words(_ s: String) -> [Substring] { s.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "(" }) }
        var ranked: [(rank: Int, index: Int, id: String)] = []
        for (index, entry) in entries.enumerated() {
            let names = codes.compactMap { entry.names[$0] }
            let terms = codes.flatMap { entry.terms[$0] ?? [] }
            let rank: Int?
            if names.contains(where: { $0.hasPrefix(query) }) { rank = 0 }
            else if names.contains(where: { words($0).contains { $0.hasPrefix(query) } }) { rank = 1 }
            else if terms.contains(where: { $0.hasPrefix(query) || words($0).contains { $0.hasPrefix(query) } }) { rank = 2 }
            else if names.contains(where: { $0.contains(query) }) { rank = 3 }
            else if terms.contains(where: { $0.contains(query) }) { rank = 4 }
            else { rank = nil }
            if let rank { ranked.append((rank, index, entry.id)) }
        }
        return ranked.sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }.map(\.id)
    }
}
