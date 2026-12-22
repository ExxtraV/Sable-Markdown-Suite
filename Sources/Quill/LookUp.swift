import Foundation

/// Something the look-up box can show as a card: a character, place, or world note, or any other note in the project.
struct LookUpItem: Equatable, Sendable, Identifiable {
    let url: URL
    /// Nil for a file that isn't a card, like an outline or a note.
    let kind: CardKind?
    let title: String
    /// What tells it apart from the others: a card's role or region, or the folder a note is in.
    let detail: String
    /// Every name it answers to.
    let names: [String]
    var id: URL { url }
}

/// Finds a card by a few letters of its name, so the writer never has to leave the page to look for it.
enum LookUp {
    static let limit = 7

    /// Everything that can be looked up: the cards first, then every Markdown file outside Manuscript that isn't one.
    static func items(project: URL, cards: [IndexedCard], files: [URL]) -> [LookUpItem] {
        let manuscript = FictionProject.folder(for: .chapter, in: project)
        let known = Set(cards.map { $0.url.standardizedFileURL.path })
        let notes = files.filter { !known.contains($0.standardizedFileURL.path) && !FolderMove.isInside($0, of: manuscript) }
        return cards.map { card in
            LookUpItem(url: card.url, kind: card.kind, title: card.title, detail: card.subtitle.isEmpty ? card.kind.title : card.subtitle, names: card.names)
        } + notes.map { url in
            let title = url.deletingPathExtension().lastPathComponent
            let folder = url.deletingLastPathComponent()
            let atTop = folder.standardizedFileURL.path == project.standardizedFileURL.path
            return LookUpItem(url: url, kind: nil, title: title, detail: atTop ? "" : folder.lastPathComponent, names: [title])
        }
    }

    /// The best matches for what has been typed. A name that starts with it comes first, then a later word that does,
    /// then a name that only contains it; cards come before notes that match as well.
    static func matches(_ query: String, in items: [LookUpItem]) -> [LookUpItem] {
        let wanted = CardIndex.normalize(query)
        guard !wanted.isEmpty else { return [] }
        func score(_ item: LookUpItem) -> Int? {
            let best = item.names.compactMap { raw -> Int? in
                let name = CardIndex.normalize(raw)
                if name == wanted { return 0 }
                if name.hasPrefix(wanted) { return 1 }
                if name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(where: { $0.hasPrefix(wanted) }) { return 2 }
                return name.contains(wanted) ? 3 : nil
            }.min()
            return best.map { $0 * 2 + (item.kind == nil ? 1 : 0) }
        }
        let scored = items.compactMap { item in score(item).map { (item: item, score: $0) } }
        return scored.sorted { a, b in
            a.score != b.score ? a.score < b.score : a.item.title.localizedStandardCompare(b.item.title) == .orderedAscending
        }.prefix(limit).map { $0.item }
    }
}
