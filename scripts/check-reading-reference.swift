import AppKit
import SwiftUI
import QuillCore

@main enum ReadingReferenceChecks {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let rendered = MarkdownReading.render("# Harbor\n\nA **bright** room with *quiet* doors. [Map](https://example.com)\n\n- A bell", family: "Charter", size: 19, spacing: 0.28)
        precondition(rendered.string.contains("Harbor\n"))
        precondition(!rendered.string.contains("**") && !rendered.string.contains("# "))
        precondition(!rendered.string.contains("https://example.com"))
        precondition(rendered.string.contains("•  A bell"))
        let bold = rendered.attribute(.font, at: (rendered.string as NSString).range(of: "bright").location, effectiveRange: nil) as! NSFont
        precondition(NSFontManager.shared.traits(of: bold).contains(.boldFontMask))
        let extras = MarkdownReading.render("One.\n\n* * *\n\n<!-- private\nnote -->\nTwo.\n\n- [ ] open\n- [x] done", family: "Charter", size: 19, spacing: 0.28)
        precondition(extras.string.contains("*  *  *") && !extras.string.contains("•  * *"), "A scene break is drawn as one: \(extras.string.debugDescription)")
        precondition(!extras.string.contains("private") && !extras.string.contains("<!--"), "Notes to yourself are hidden")
        precondition(extras.string.contains("☐  open") && extras.string.contains("☑  done"), "Tasks show their boxes")
        precondition(NSImage(contentsOfFile: "Assets/Sable.icns") != nil)
        let sentence = "The clever fox runs quickly."
        let classes = SentenceStructure.words(in: sentence, enabled: 31)
        precondition(classes.contains { $0.kind == .noun })
        precondition(classes.contains { $0.kind == .verb })
        precondition(SentenceStructure.words(in: "`fox runs quickly`", enabled: 31).isEmpty)
        precondition(SentenceStructure.words(in: sentence, enabled: 0).isEmpty)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("quill-reference-check-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("Reference.md")
        try Data("# Original\n".utf8).write(to: url)
        let document = try ParallelDocument.open(url: url, host: nil)
        precondition(document.text == "# Original\n")
        document.edit("# Updated\n\n**Bold** is still Markdown.\n")
        precondition(document.isDocumentEdited)
        precondition(NSDocumentController.shared.document(for: url) === document)
        let reused = try ParallelDocument.open(url: url, host: nil)
        precondition(reused === document)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            document.save(to: url, ofType: "net.daringfireball.markdown", for: .saveOperation) { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            }
        }
        let saved = try String(contentsOf: url, encoding: .utf8)
        precondition(saved == document.text)
        precondition(!document.isDocumentEdited)

        // Changed outside Sable while edited here: nothing is saved over it until the writer chooses
        func save() async -> Error? { await withCheckedContinuation { c in document.saveParallel { c.resume(returning: $0) } } }
        func disk() -> String { (try? String(contentsOf: url, encoding: .utf8)) ?? "<unreadable>" }
        document.edit("Mine: written in the pane.\n")
        try Data("Theirs: written on another Mac.\n".utf8).write(to: url, options: .atomic)
        let refused = await save()
        precondition(refused is ParallelConflictError && document.conflict, "The save stops: \(String(describing: refused))")
        precondition(disk() == "Theirs: written on another Mac.\n", "The other version is untouched")
        let autosaved: Error? = await withCheckedContinuation { c in document.autosave(withImplicitCancellability: false) { c.resume(returning: $0) } }
        precondition(autosaved != nil && disk() == "Theirs: written on another Mac.\n", "Autosave stops too")
        let kept: Error? = await withCheckedContinuation { c in document.keepMine { c.resume(returning: $0) } }
        precondition(kept == nil && !document.conflict && disk() == "Mine: written in the pane.\n", "Keep Mine saves the pane's text: \(String(describing: kept))")
        let theirsCopy = try String(contentsOf: document.lastKept!, encoding: .utf8)
        precondition(theirsCopy == "Theirs: written on another Mac.\n", "The other version is in the Trash")
        try FileManager.default.removeItem(at: document.lastKept!)

        document.edit("Mine again.\n")
        try Data("Theirs again.\n".utf8).write(to: url, options: .atomic)
        _ = await save()
        precondition(document.conflict, "A second conflict")
        document.useSavedFile()
        precondition(!document.conflict && document.text == "Theirs again.\n" && !document.isDocumentEdited, "Use Saved File loads it")
        let mineCopy = try String(contentsOf: document.lastKept!, encoding: .utf8)
        precondition(mineCopy == "Mine again.\n" && disk() == "Theirs again.\n", "The pane's text is in the Trash; the file is as it was")
        try FileManager.default.removeItem(at: document.lastKept!)
        document.edit("Saved normally.\n")
        let normal = await save()
        precondition(normal == nil && disk() == "Saved normally.\n", "An ordinary save still works")

        // Replace in Project and revision restores read and write coordinated: an open copy saves first, then reloads
        document.edit("Unsaved words in the pane.\n")
        let seen = try await Task.detached { try SafeFile.readText(url) }.value
        precondition(seen == "Unsaved words in the pane.\n" && !document.isDocumentEdited, "A coordinated read gets the pane's unsaved words")
        try await Task.detached { try SafeFile.writeText("Written by a replacement.\n", to: url) }.value
        for _ in 0..<50 where document.text != "Written by a replacement.\n" { try await Task.sleep(nanoseconds: 100_000_000) }
        precondition(document.text == "Written by a replacement.\n" && !document.conflict, "And a coordinated write reloads it")

        // Moved to the Trash outside Sable: the document follows, says so, and Put Back brings it home
        var trashed: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
        for _ in 0..<50 where document.fileURL?.standardizedFileURL == url.standardizedFileURL { try await Task.sleep(nanoseconds: 100_000_000) }
        document.checkWhereabouts()
        precondition(document.whereabouts == .inTrash && document.lastPlacedURL?.standardizedFileURL == url.standardizedFileURL, "In the Trash: \(String(describing: document.fileURL))")
        document.putBack()
        for _ in 0..<50 where document.fileURL?.standardizedFileURL != url.standardizedFileURL { try await Task.sleep(nanoseconds: 100_000_000) }
        document.checkWhereabouts()
        precondition(document.whereabouts == .inPlace && disk() == "Written by a replacement.\n", "Put back where it was, words intact")
        precondition((trashed as URL?).map { !FileManager.default.fileExists(atPath: $0.path) } ?? true, "Nothing is left in the Trash")

        // Words typed while the file is in the Trash never go there, and Put Back brings the file home with them
        let bin = root.appendingPathComponent(".Trashes", isDirectory: true), binned = bin.appendingPathComponent("Reference.md")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try FolderMove.coordinatedMove(from: url, to: binned)
        document.checkWhereabouts()
        precondition(document.whereabouts == .inTrash && document.fileURL == nil, "Let go of: \(String(describing: document.fileURL))")
        document.edit("Typed after it was trashed.\n")
        try document.checkAutosavingSafety()
        let recovery: Error? = await withCheckedContinuation { c in document.autosave(withImplicitCancellability: false) { c.resume(returning: $0) } }
        document.checkWhereabouts()
        precondition(recovery == nil && document.isDocumentEdited && document.whereabouts == .inTrash, "Still unsaved, and still said to be in the Trash: \(String(describing: recovery))")
        precondition((try? String(contentsOf: binned, encoding: .utf8)) == "Written by a replacement.\n", "Nothing is written into the Trash")
        let nowhere = await save()
        precondition(nowhere != nil && document.isDocumentEdited, "Save says why it can't")
        func putBack() async -> Error? { await withCheckedContinuation { c in document.putBack { c.resume(returning: $0) } } }
        let home = await putBack()
        precondition(home == nil && disk() == "Typed after it was trashed.\n" && !FileManager.default.fileExists(atPath: binned.path), "Home with the new words: \(String(describing: home)), \(disk())")
        precondition(document.whereabouts == .inPlace && !document.isDocumentEdited && !document.conflict, "And saved")
        document.edit("Written by a replacement.\n")
        let goesOn = await save()
        precondition(goesOn == nil && disk() == "Written by a replacement.\n", "Saving goes on there: \(String(describing: goesOn))")

        // A Trash that won't give the file up (macOS can refuse Sable a file another program put there): Put Back writes
        // the words here back to the file's place, and never over a file that has taken it
        let guarded = root.appendingPathComponent(".Trash", isDirectory: true), stuck = guarded.appendingPathComponent("Reference.md")
        try FileManager.default.createDirectory(at: guarded, withIntermediateDirectories: true)
        try FolderMove.coordinatedMove(from: url, to: stuck)
        document.checkWhereabouts()
        precondition(document.whereabouts == .inTrash, "In the guarded Trash: \(String(describing: document.fileURL))")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: guarded.path)
        document.edit("Typed while it was in the Trash.\n")
        try Data("Someone else's.\n".utf8).write(to: url)
        let taken = await putBack()
        precondition(taken != nil && disk() == "Someone else's.\n" && document.text == "Typed while it was in the Trash.\n", "A file in its place is never replaced")
        try FileManager.default.removeItem(at: url)
        let rescued = await putBack()
        precondition(rescued == nil && disk() == "Typed while it was in the Trash.\n", "The words are back in their place: \(String(describing: rescued)), \(disk())")
        precondition(document.fileURL?.standardizedFileURL == url.standardizedFileURL && document.whereabouts == .inPlace && !document.isDocumentEdited, "And the pane goes on there")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: guarded.path)
        precondition((try? String(contentsOf: stuck, encoding: .utf8)) == "Written by a replacement.\n", "The file in the Trash is left as it was")

        // Renamed in Sable: the pane follows, says nothing, and the next save goes to the new name
        let renamed = root.appendingPathComponent("Harbor Notes.md")
        try FolderMove.coordinatedMove(from: url, to: renamed)
        for _ in 0..<50 where document.fileURL?.lastPathComponent != "Harbor Notes.md" { try await Task.sleep(nanoseconds: 100_000_000) }
        document.checkWhereabouts(); document.checkWhereabouts()
        precondition(document.whereabouts == .inPlace, "Renamed, not missing: \(String(describing: document.fileURL))")
        document.edit("Written after the rename.\n")
        let afterRename = await save()
        precondition(afterRename == nil && (try? String(contentsOf: renamed, encoding: .utf8)) == "Written after the rename.\n" && !FileManager.default.fileExists(atPath: url.path), "Saved under the new name")
        document.edit("Written by a replacement.\n")
        try FolderMove.coordinatedMove(from: renamed, to: url)
        for _ in 0..<50 where document.fileURL?.lastPathComponent != "Reference.md" { try await Task.sleep(nanoseconds: 100_000_000) }
        let back = await save()
        precondition(back == nil && disk() == "Written by a replacement.\n", "And back again")

        // Saved by something else while nothing here is unsaved: a World page picks up the newer version. With unsaved
        // words it changes nothing, and the save asks.
        try await Task.sleep(nanoseconds: 50_000_000)
        try "Saved elsewhere.\n".write(to: url, atomically: true, encoding: .utf8)
        document.catchUpWithFile()
        precondition(document.text == "Saved elsewhere.\n" && !document.isDocumentEdited && !document.isBehindFile, "The newer version is loaded: \(document.text)")
        document.edit("Written by a replacement.\n")
        document.catchUpWithFile()
        precondition(document.text == "Written by a replacement.\n", "Unsaved words are never replaced")
        let afterCatchUp = await save()
        precondition(afterCatchUp == nil && disk() == "Written by a replacement.\n", "And save as usual: \(String(describing: afterCatchUp))")

        // Deleted outright: the words stay, and Save Again writes the file back. One look could catch a rename halfway,
        // so the file is called deleted once it is still gone on the next.
        try FileManager.default.removeItem(at: url)
        document.checkWhereabouts()
        precondition(document.whereabouts == .inPlace, "Not yet")
        document.checkWhereabouts()
        precondition(document.whereabouts == .missing && document.text == "Written by a replacement.\n", "Missing, words kept")
        let resaved: Error? = await withCheckedContinuation { c in document.saveAgain { c.resume(returning: $0) } }
        precondition(resaved == nil && disk() == "Written by a replacement.\n" && document.whereabouts == .inPlace, "Saved again: \(String(describing: resaved))")
        document.close()
        print("Passed: clean reading, bold rendering, safe links, list rendering, icon decoding, parts of speech, code exclusion, tracked parallel edits/reuse, exact native save, coordinated reads/writes reaching the open copy, files renamed in Sable followed, files trashed or deleted outside Sable (Put Back, Save Again), and outside changes never saved over (Keep Mine / Use Saved File keep the other version in the Trash).")
    }
}
