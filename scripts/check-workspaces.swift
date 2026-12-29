import Foundation

@main enum WorkspaceChecks {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("quill-workspaces-\(getpid())")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let project = try FictionProject.create(named: "Book", in: root, starterFiles: false)
        func write(_ path: String, _ text: String) throws {
            let url = project.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        try write("Manuscript/Chapter 1.md", "# The Pier\n")
        try write("Manuscript/Act One/Chapter 2.md", "# The Gate\n")
        try write("Outline/Outline.md", "# Outline\n")
        try write("Characters/Marren Vale.md", "---\ntype: character\nrole: Ferry pilot\n---\n\n# Marren Vale\n")
        try write("Characters/Villains/Old Tam.md", "# Old Tam\n")
        try write("Locations/The Pier.md", "# The Pier\n")
        try write("World/Bell Law.md", "# Bell Law\n")
        try write("Notes/Herons.md", "Herons, mostly.\n")
        try write("Research/Tides.md", "Twice a day.\n")

        let items = LookUp.items(project: project, cards: CardIndex.load(project: project), files: ProjectSearch.markdownFiles(in: project))
        let entries = WorldContents.entries(project: project, items: items)
        func titles(_ section: WorldSection) -> [String] { entries.filter { $0.section == section }.map(\.title) }
        func detail(_ title: String) -> String? { entries.first { $0.title == title }?.detail }

        precondition(!entries.contains { $0.url.path.contains("/Manuscript/") }, "Chapters stay in Draft: \(entries.map(\.title))")
        precondition(entries.count == items.count, "Everything else has a place in World")
        precondition(titles(.story) == ["Concept", "Outline"], "The Concept note leads the outline: \(titles(.story))")
        precondition(titles(.characters) == ["Marren Vale", "Old Tam"], "Characters, in folders too: \(titles(.characters))")
        precondition(titles(.locations) == ["The Pier"] && titles(.lore) == ["Bell Law"], "Locations and world notes")
        precondition(titles(.notes) == ["Herons", "Start Here", "Tides"], "Everything else is a note: \(titles(.notes))")
        precondition(detail("Marren Vale") == "Ferry pilot" && detail("Old Tam") == "" && detail("Herons") == "" && detail("Tides") == "Research",
                     "A detail is shown only when the section doesn't already say it")

        // Where the caret starts on a page that hasn't been opened yet
        precondition(WorldContents.bodyStart(of: "# Plain\n") == 0 && WorldContents.bodyStart(of: "") == 0)
        let card = "---\ntype: character\n---\n\n# Mara\n"
        precondition((card as NSString).substring(from: WorldContents.bodyStart(of: card)) == "# Mara\n", "Past the details at the top")
        for empty in ["---\ntype: lore\n---", "---\ntype: lore\n---\n", "---\ntype: lore\n---\n\n"] {
            precondition(WorldContents.bodyStart(of: empty) == (empty as NSString).length, "A card with nothing under its details starts at its end")
        }
        precondition(WorldContents.bodyStart(of: "---\nnever closed\n") == 0, "An unfinished block is ordinary text")

        // The heading that is renamed along with a file
        func heading(_ text: String) -> String? { WorldContents.headingRange(in: text).map { (text as NSString).substring(with: $0) } }
        precondition(heading(card) == "Mara" && heading("\n\n#  Old Tam  \nBody") == "Old Tam" && heading("# # Hash") == "# Hash", "The words of the heading, without its mark")
        precondition(heading("Body\n# Later\n") == nil && heading("## Smaller\n") == nil && heading("#\n") == nil && heading("") == nil, "Only a heading the page opens with")
        let emoji = "---\ntype: character\n---\n# 🦊 Fox\n\nFox.\n"
        precondition((emoji as NSString).replacingCharacters(in: WorldContents.headingRange(in: emoji)!, with: "Wren") == "---\ntype: character\n---\n# Wren\n\nFox.\n", "Nothing but the heading changes")
        let tam = URL(fileURLWithPath: "/p/Characters/Old Tam.md")
        precondition(RenameRequest(url: tam, text: "# old tam\n").headingMatches && !RenameRequest(url: tam, text: "# Tam\n").headingMatches)
        precondition(RenameRequest(url: tam, text: "Tam.\n").heading == nil && RenameRequest(url: tam, text: nil).heading == nil && RenameRequest(url: tam, text: nil).name == "Old Tam", "Nothing to offer without a heading")

        // The line that waits at the bottom of World
        let draft = "---\ncharacters: Mara\n---\n\n# The Pier\n\nThe bell rang twice. Mara *never* looked up. The tide did.\n\n"
        func at(_ words: String) -> Int { let range = (draft as NSString).range(of: words); return range.location + range.length }
        precondition(DraftLine.text(in: draft, at: at("never")) == "Mara never looked up.", "The sentence the caret is in: \(DraftLine.text(in: draft, at: at("never")) ?? "nil")")
        precondition(DraftLine.text(in: draft, at: at("rang")) == "The bell rang twice.")
        precondition(DraftLine.text(in: draft, at: (draft as NSString).length) == "The tide did.", "On an empty line, the last thing written")
        precondition(DraftLine.text(in: draft, at: at("# The Pier")) == "The Pier", "A heading, without its marks")
        precondition(DraftLine.text(in: draft, at: 0) == "The Pier", "Never the details at the top of the file")
        precondition(DraftLine.text(in: "", at: 0) == nil && DraftLine.text(in: "\n\n***\n", at: 5) == nil, "Nothing written, nothing shown")
        precondition(DraftLine.text(in: "Short.", at: 9_999) == "Short.", "A caret past the end is brought back")
        let long = (1...60).map { "word\($0)" }.joined(separator: " ") + "."
        let shown = DraftLine.text(in: long, at: 200) ?? ""
        precondition(shown.hasPrefix("…word") && shown.hasSuffix("word60.") && shown.count <= DraftLine.limit + 1, "A long sentence keeps its end: \(shown)")

        print("Passed: what World lists and where, where the caret starts, the heading renamed with a file, and the line that leads back to the draft.")
    }
}
