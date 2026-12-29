import Foundation

// A Fiction Project has two workspaces, and the writer is in one at a time. Draft is the manuscript. World is
// everything else in the project: the outline, the cards, and the notes. This file decides what World lists and what
// it says about the draft waiting behind it; the views are in WorldDesk.swift and WorldPage.swift.

/// The parts of World's list, in the order they appear.
enum WorldSection: String, CaseIterable, Sendable {
    case story, characters, locations, lore, notes

    var title: String {
        switch self {
        case .story: return "Story"
        case .characters: return "Characters"
        case .locations: return "Locations"
        case .lore: return "World Notes"
        case .notes: return "Notes"
        }
    }
    /// What its + button makes. Nil for a plain Markdown file.
    var item: NewProjectItem? {
        switch self { case .characters: return .character; case .locations: return .location; case .lore: return .lore; case .story, .notes: return nil }
    }
    var addTitle: String {
        switch self { case .story: return "New Outline"; case .notes: return "New Note"; default: return item?.title ?? "" }
    }
    /// The project folder a plain file made here goes in.
    var folderName: String? {
        switch self { case .story: return FictionProject.outlineFolder; case .notes: return "Notes"; default: return nil }
    }
}

/// One page in World's list.
struct WorldEntry: Equatable, Sendable, Identifiable {
    let url: URL
    let section: WorldSection
    let title: String
    /// What tells it apart: a card's role or region, or the folder a note is in. Empty when the section already says it.
    let detail: String
    var id: URL { url }
}

enum WorldContents {
    /// Sorts everything outside Manuscript into sections. `items` come from `LookUp.items`, which leaves chapters out.
    static func entries(project: URL, items: [LookUpItem]) -> [WorldEntry] {
        let outline = project.appendingPathComponent(FictionProject.outlineFolder, isDirectory: true)
        let notes = project.appendingPathComponent("Notes", isDirectory: true)
        let concept = FictionProject.conceptURL(in: project).standardizedFileURL.path
        let entries = items.map { item -> WorldEntry in
            let section: WorldSection
            switch item.kind {
            case .character?: section = .characters
            case .location?: section = .locations
            case .lore?: section = .lore
            case nil: section = item.url.standardizedFileURL.path == concept || FolderMove.isInside(item.url, of: outline) ? .story : .notes
            }
            let folder = item.url.deletingLastPathComponent().standardizedFileURL
            let plain = item.detail == item.kind?.title || (item.kind == nil && [outline, notes].contains { $0.standardizedFileURL.path == folder.path })
            return WorldEntry(url: item.url, section: section, title: item.title, detail: plain ? "" : item.detail)
        }
        return entries.sorted { a, b in
            // The Concept note is where a story starts, so it leads the outline.
            let first = (a.url.standardizedFileURL.path == concept, b.url.standardizedFileURL.path == concept)
            if first.0 != first.1 { return first.0 }
            let order = a.title.localizedStandardCompare(b.title)
            return order == .orderedSame ? a.url.path < b.url.path : order == .orderedAscending
        }
    }

    /// The words of the heading a page opens with, which is a card's name in World's list. Nil when it opens with anything else.
    static func headingRange(in text: String) -> NSRange? {
        let ns = text as NSString
        var location = bodyStart(of: text)
        while location < ns.length {
            var end = 0, contentsEnd = 0
            ns.getLineStart(nil, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: location, length: 0))
            let line = ns.substring(with: NSRange(location: location, length: contentsEnd - location))
            let words = line.trimmingCharacters(in: .whitespaces)
            guard words.isEmpty else {
                let title = line.hasPrefix("# ") ? words.dropFirst(2).trimmingCharacters(in: .whitespaces) : ""
                guard !title.isEmpty else { return nil }
                let found = (line as NSString).range(of: title, options: .backwards)
                return NSRange(location: location + found.location, length: found.length)
            }
            location = end
        }
        return nil
    }

    /// Where the caret goes on a page opened for the first time: past the details between the `---` lines at the top.
    static func bodyStart(of text: String) -> Int {
        let ns = text as NSString
        var start = 0, end = 0, contentsEnd = 0
        func next(from location: Int) -> String {
            ns.getLineStart(&start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: location, length: 0))
            return ns.substring(with: NSRange(location: start, length: contentsEnd - start)).trimmingCharacters(in: .whitespaces)
        }
        guard ns.length > 0, next(from: 0) == "---" else { return 0 }
        while end < ns.length {
            let line = next(from: end)
            guard line == "---" || line == "..." else { continue }
            // The blank lines under the block belong to it.
            while end < ns.length {
                let body = end
                if !next(from: body).isEmpty { return body }
            }
            return ns.length
        }
        return 0
    }
}

/// A World page about to get a new file name, and maybe a new heading to match.
struct RenameRequest: Equatable, Sendable {
    let url: URL
    let name: String
    /// What the page's heading says now. Nil when it has none, or it can't be changed from World.
    let heading: String?

    init(url: URL, text: String?) {
        self.url = url
        name = url.deletingPathExtension().lastPathComponent
        heading = text.flatMap { text in WorldContents.headingRange(in: text).map { (text as NSString).substring(with: $0) } }
    }
    /// The heading and the file say the same thing, so one is hardly ever renamed without the other.
    var headingMatches: Bool { heading?.localizedCaseInsensitiveCompare(name) == .orderedSame }
}

/// The sentence the writer was on when they left the draft, shown in World as the way back to it.
enum DraftLine {
    static let limit = 90

    /// The sentence at `caret`, or the last one before it, without its Markdown marks. Nil when nothing is written there.
    static func text(in document: String, at caret: Int) -> String? {
        let ns = document as NSString
        let top = WorldContents.bodyStart(of: document)
        var location = min(max(top, caret), ns.length)
        while true {
            let line = ns.lineRange(for: NSRange(location: location, length: 0))
            if line.length > 0, let found = sentence(ns.substring(with: line), at: location - line.location) { return found }
            guard line.location > top else { return nil }
            location = line.location - 1
        }
    }

    private static func sentence(_ line: String, at caret: Int) -> String? {
        var chosen: String?
        let ns = line as NSString
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .bySentences) { found, range, _, stop in
            if let found, let clean = clean(found), chosen == nil || range.location < caret { chosen = clean }
            if range.location >= caret { stop.pointee = true }
        }
        return chosen.map(shortened)
    }

    private static func clean(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while let first = text.first, "#>-+ ".contains(first) { text.removeFirst() }
        text = text.replacingOccurrences(of: "*", with: "").replacingOccurrences(of: "~~", with: "").trimmingCharacters(in: .whitespaces)
        return text.contains { $0.isLetter || $0.isNumber } ? text : nil
    }

    /// A long sentence keeps its end, which is the part the writer was on, cut at a word.
    private static func shortened(_ text: String) -> String {
        guard text.count > limit else { return text }
        let tail = text.suffix(limit)
        let words = tail.firstIndex(of: " ").map { tail[tail.index(after: $0)...] } ?? tail
        return "…" + words
    }
}
