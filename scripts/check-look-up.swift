import Foundation

@main enum LookUpChecks {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("quill-look-up-\(getpid())")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let project = try FictionProject.create(named: "Book", in: root, starterFiles: false)
        func write(_ path: String, _ text: String) throws {
            let url = project.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        try write("Characters/Marren Vale.md", "---\ntype: character\nrole: Ferry pilot\naliases: Mara, The Pilot\n---\n\n# Marren Vale\n")
        try write("Characters/Old Tam.md", "---\ntype: character\n---\n\n# Old Tam\n")
        try write("Locations/The Pier.md", "---\ntype: location\nregion: Low Town\n---\n\n# The Pier\n")
        try write("World/Émigré Law.md", "---\ntype: lore\n---\n\n# Émigré Law\n")
        try write("Notes/Marsh birds.md", "Herons, mostly.\n")
        try write("Manuscript/Marren leaves.md", "# Marren leaves\n")
        try write("Manuscript/Act One/Marren returns.md", "# Marren returns\n")

        let items = LookUp.items(project: project, cards: CardIndex.load(project: project), files: ProjectSearch.markdownFiles(in: project))
        func titles(_ query: String) -> [String] { LookUp.matches(query, in: items).map(\.title) }

        precondition(!items.contains { $0.title.contains("leaves") || $0.title.contains("returns") }, "Chapters are the page, not the world: \(items.map(\.title))")
        precondition(Set(items.map(\.url.path)).count == items.count, "Nothing is listed twice: \(items.map(\.title))")
        precondition(titles("mar") == ["Marren Vale", "Marsh birds"], "Cards come before notes that match as well: \(titles("mar"))")
        precondition(titles("PILOT") == ["Marren Vale"], "An alias finds the card, whatever the case: \(titles("PILOT"))")
        precondition(titles("mara") == ["Marren Vale"] && titles("pier") == ["The Pier"], "A later word counts as a name's start")
        precondition(titles("emigre") == ["Émigré Law"], "Accents don't get in the way: \(titles("emigre"))")
        precondition(titles("ale") == ["Marren Vale"], "Letters inside a name still find it: \(titles("ale"))")
        precondition(titles("").isEmpty && titles("   ").isEmpty && titles("zzz").isEmpty, "Nothing typed, nothing shown")
        precondition(items.first { $0.title == "Marren Vale" }?.detail == "Ferry pilot" && items.first { $0.title == "Old Tam" }?.detail == "Character")
        precondition(items.first { $0.title == "Marsh birds" }?.kind == nil && items.first { $0.title == "Marsh birds" }?.detail == "Notes")

        // Ranking and the limit, without files
        func note(_ title: String) -> LookUpItem { LookUpItem(url: root.appendingPathComponent(title), kind: nil, title: title, detail: "", names: [title]) }
        let ranked = [note("Baltan"), note("Low Tan"), note("Tansy"), note("Tan")]
        precondition(LookUp.matches("tan", in: ranked).map(\.title) == ["Tan", "Tansy", "Low Tan", "Baltan"], "Exact, then starts with, then a later word, then anywhere")
        precondition(LookUp.matches("n", in: (1...30).map { note("Note \($0)") }).count == LookUp.limit, "Never a list to scroll")

        print("Passed: look-up entries (cards, aliases, notes, no chapters) and how matches are ranked.")
    }
}
