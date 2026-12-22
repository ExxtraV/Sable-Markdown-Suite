import Foundation

/// Records what the conversion asked to snapshot.
final class SnapshotRecord: @unchecked Sendable { var files: [URL] = [] }

@main enum ProjectBrowserChecks {
    @MainActor static func main() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("quill-project-browser-\(UUID())").standardizedFileURL
        try fm.createDirectory(at: root.appendingPathComponent("Loose Notes"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        // Isolate the browser's stored preferences from the developer's real ones.
        func same(_ a: URL?, _ b: URL?) -> Bool { a?.standardizedFileURL.path == b?.standardizedFileURL.path }
        let browser = FolderBrowser()
        try browser.choose(root)
        precondition(browser.projectURL == nil && same(browser.viewRoot, root))

        // Create a project from the library: the desk moves inside it.
        let project = try browser.createProject(named: "Saltmarsh", starterFiles: true).standardizedFileURL
        precondition(same(browser.projectURL, project) && browser.project?.title == "Saltmarsh")
        precondition(same(browser.viewRoot, project) && same(browser.current, project))
        precondition(browser.breadcrumbs.map(\.lastPathComponent) == ["Saltmarsh"], "The trail starts at the project, not above it")
        precondition(browser.canLeaveProject)
        do { _ = try browser.createProject(named: "Nested", starterFiles: false); preconditionFailure() } catch FictionProjectError.alreadyProject {}

        // Manuscript is always pinned and red by default, and only inside its own project
        let manuscript = project.appendingPathComponent("Manuscript")
        let characters = project.appendingPathComponent("Characters")
        precondition(browser.isManuscript(manuscript) && browser.isPinned(manuscript) && browser.color(of: manuscript) == .red)
        precondition(!browser.isManuscript(characters) && !browser.isPinned(characters) && browser.color(of: characters) == nil)
        browser.setColor(.blue, for: manuscript)
        precondition(browser.color(of: manuscript) == .blue, "A color you choose wins over the default")
        browser.setColor(nil, for: manuscript)
        precondition(browser.color(of: manuscript) == .red && browser.isPinned(manuscript))

        // The "+" on project folders: what each one adds, including folders nested inside them
        precondition(browser.projectItem(forFolder: manuscript) == .chapter)
        precondition(browser.projectItem(forFolder: characters) == .character)
        precondition(browser.projectItem(forFolder: project.appendingPathComponent("Locations")) == .location)
        precondition(browser.projectItem(forFolder: project.appendingPathComponent("World")) == .lore)
        precondition(browser.projectItem(forFolder: project.appendingPathComponent("Notes")) == nil && browser.projectItem(forFolder: project.appendingPathComponent("Images")) == nil)
        precondition(browser.projectItem(forFolder: project) == nil, "The project itself has no +")
        precondition(browser.projectItem(forFolder: root.appendingPathComponent("Loose Notes")) == nil, "Nor do folders outside it")
        let villains = characters.appendingPathComponent("Villains")
        try fm.createDirectory(at: villains, withIntermediateDirectories: true)
        precondition(browser.projectItem(forFolder: villains) == .character, "A folder inside Characters adds characters")
        let baron = try browser.createProjectItem(.character, named: "Baron Ash", in: villains)
        precondition(baron.deletingLastPathComponent().lastPathComponent == "Villains" && baron.lastPathComponent == "Baron Ash.md")
        let ninth = try browser.createProjectItem(.chapter, named: "Chapter 9", in: manuscript)
        precondition(ninth.deletingLastPathComponent().lastPathComponent == "Manuscript", "Chapters go straight into Manuscript")
        try fm.removeItem(at: ninth)   // keep the later chapter-order checks tidy
        do { _ = try browser.createProjectItem(.character, named: "Escape", in: root); preconditionFailure() } catch FolderMoveError.outsideRoot {}

        // Chapters in folders inside Manuscript
        let act = manuscript.appendingPathComponent("Act One")
        try fm.createDirectory(at: act, withIntermediateDirectories: true)
        precondition(browser.projectItem(forFolder: act) == .chapter, "A folder inside Manuscript adds chapters")
        for name in ["Chapter 5.md", "Chapter 6.md"] { try "# \(name)\n".write(to: act.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        let fifth = act.appendingPathComponent("Chapter 5.md"), sixth = act.appendingPathComponent("Chapter 6.md")
        precondition(browser.isChapter(fifth) && !browser.isChapter(act) && browser.chapterPath(of: fifth) == "Act One/Chapter 5.md" && browser.chapterPath(of: manuscript) == nil)
        try browser.moveChapter(sixth, to: 0)
        precondition(browser.chapterNames(in: act) == ["Chapter 6.md", "Chapter 5.md"] && browser.project?.chapterOrder == ["Chapter 1.md", "Act One/Chapter 6.md", "Act One/Chapter 5.md"], "\(browser.project?.chapterOrder ?? [])")
        try browser.moveChapter(manuscript.appendingPathComponent("Chapter 1.md"), to: 1)
        precondition(browser.project?.chapterOrder == ["Act One/Chapter 6.md", "Act One/Chapter 5.md", "Chapter 1.md"], "The folder keeps its own order when something beside it moves")
        // Putting a chapter in an act moves its file there; taking it out moves it back
        let loner = manuscript.appendingPathComponent("Chapter 1.md")
        try browser.placeChapter(loner, in: "Act One", at: 0)
        precondition(!fm.fileExists(atPath: loner.path) && fm.fileExists(atPath: act.appendingPathComponent("Chapter 1.md").path))
        precondition(browser.project?.chapterOrder == ["Act One/Chapter 1.md", "Act One/Chapter 6.md", "Act One/Chapter 5.md"], "\(browser.project?.chapterOrder ?? [])")
        try "taken".write(to: loner, atomically: true, encoding: .utf8)
        do { try browser.placeChapter(act.appendingPathComponent("Chapter 1.md"), in: ""); preconditionFailure("A taken name is refused") } catch FolderMoveError.exists {}
        precondition(browser.project?.chapterOrder?.first == "Act One/Chapter 1.md", "A refused move leaves the order alone")
        try fm.removeItem(at: loner)
        try browser.placeChapter(act.appendingPathComponent("Chapter 1.md"), in: "")
        precondition(fm.fileExists(atPath: loner.path) && browser.project?.chapterOrder == ["Act One/Chapter 6.md", "Act One/Chapter 5.md", "Chapter 1.md"])
        let part = try browser.rename(BrowserEntry(url: act, isDirectory: true), to: "Part One")
        precondition(browser.project?.chapterOrder == ["Part One/Chapter 6.md", "Part One/Chapter 5.md", "Chapter 1.md"], "Renaming the folder keeps its chapters' places")
        try fm.removeItem(at: part)
        var untouched = FictionProject.load(project)!
        untouched.chapterOrder = nil
        try FictionProject.writeMarker(untouched, in: project)
        try browser.setWordGoal(nil)   // reads the project again

        // Chapter order and goal are saved in the project, and a renamed chapter keeps its place
        precondition(browser.project?.chapterOrder == nil && browser.project?.wordGoal == nil)
        let second = try browser.createProjectItem(.chapter, named: "Chapter 2")
        try browser.setChapterOrder(["Chapter 2.md", "Chapter 1.md"])
        precondition(browser.project?.chapterOrder == ["Chapter 2.md", "Chapter 1.md"])
        precondition(FictionProject.load(project)?.chapterOrder == ["Chapter 2.md", "Chapter 1.md"], "Saved to disk, not just remembered")
        let opening = try browser.rename(BrowserEntry(url: second, isDirectory: false), to: "Opening")
        precondition(opening.lastPathComponent == "Opening.md" && browser.project?.chapterOrder == ["Opening.md", "Chapter 1.md"], "A renamed chapter keeps its slot")
        // Reordering from the Files tab shares the Manuscript tab's saved order
        let chapterOne = project.appendingPathComponent("Manuscript/Chapter 1.md")
        precondition(browser.isChapter(chapterOne) && browser.isChapter(opening) && !browser.isChapter(project.appendingPathComponent("Characters/Example Character.md")))
        precondition(!browser.isChapter(project.appendingPathComponent("Manuscript")), "The folder itself isn't a chapter")
        try browser.reorderChapter(chapterOne, onto: opening)
        precondition(browser.project?.chapterOrder == ["Chapter 1.md", "Opening.md"] && browser.chapterNames() == ["Chapter 1.md", "Opening.md"])
        try browser.moveChapter(opening, to: 0)
        precondition(browser.chapterNames() == ["Opening.md", "Chapter 1.md"])
        try browser.moveChapter(opening, to: 99)
        precondition(browser.chapterNames() == ["Chapter 1.md", "Opening.md"], "Out-of-range moves land at the end")
        try browser.moveChapter(opening, to: -4)
        precondition(browser.chapterNames() == ["Opening.md", "Chapter 1.md"], "…or the start")
        try browser.setWordGoal(80_000)
        precondition(browser.project?.wordGoal == 80_000)
        try browser.setWordGoal(nil)
        precondition(browser.project?.wordGoal == nil && browser.project?.chapterOrder != nil)

        // Selecting several items: ⌘-click toggles, ⇧-click and ⇧-arrows extend, ⌘A selects all
        let shownEntries = ["a", "b", "c", "d", "e"].map { BrowserEntry(url: root.appendingPathComponent("\($0).md"), isDirectory: false) }
        browser.recordDisplayed(shownEntries)
        let u = shownEntries.map(\.url)
        browser.click(u[0], command: false, shift: false)
        precondition(browser.selectedURLs == [u[0]] && browser.selection == u[0])
        browser.click(u[2], command: false, shift: true)
        precondition(browser.selectedURLs == Set(u[0...2]) && browser.selection == u[0], "Shift-click selects the range")
        browser.click(u[1], command: true, shift: false)
        precondition(browser.selectedURLs == [u[0], u[2]] && browser.selection == u[0], "Command-click removes one from the selection")
        browser.click(u[4], command: true, shift: false)
        precondition(browser.selectedURLs == [u[0], u[2], u[4]] && browser.selection == u[4], "…and adds one")
        browser.click(u[3], command: false, shift: false)
        precondition(browser.selectedURLs == [u[3]], "A plain click starts over")
        browser.extendSelection(by: 1)
        precondition(browser.selectedURLs == [u[3], u[4]], "Shift-down extends")
        browser.extendSelection(by: -1)
        precondition(browser.selectedURLs == [u[3]], "…and shift-up shrinks it back")
        browser.extendSelection(by: -1); browser.extendSelection(by: -1)
        precondition(browser.selectedURLs == Set(u[1...3]), "Extends upward from the anchor")
        precondition(browser.trashTargets(for: shownEntries[2]).map(\.url) == Array(u[1...3]), "Trashing an item in the selection trashes them all")
        precondition(browser.trashTargets(for: shownEntries[0]).map(\.url) == [u[0]], "Trashing an item outside it trashes just that item")
        precondition(browser.dragSet(for: [u[2]]) == Array(u[1...3]), "Dragging one of several selected items moves them all")
        precondition(browser.dragSet(for: [u[0]]) == [u[0]], "Dragging an unselected item moves just it")
        browser.selectAllDisplayed()
        precondition(browser.selectedURLs == Set(u))
        browser.selection = nil
        precondition(browser.selectedURLs.isEmpty)

        // Trashing several items at once, then Undo brings every one back
        let bulk = root.appendingPathComponent("Bulk \(UUID().uuidString.prefix(6))")
        try fm.createDirectory(at: bulk.appendingPathComponent("Folder"), withIntermediateDirectories: true)
        for name in ["One.md", "Two.md", "Three.md", "Folder/Inside.md"] { try Data(name.utf8).write(to: bulk.appendingPathComponent(name)) }
        let victims = ["One.md", "Two.md", "Three.md", "Folder", "Folder/Inside.md"].map { BrowserEntry(url: bulk.appendingPathComponent($0), isDirectory: $0 == "Folder") }
        do { try browser.trash(victims, protecting: [bulk.appendingPathComponent("Two.md")]); preconditionFailure() } catch FolderTrashError.inUse {}
        precondition(fm.fileExists(atPath: bulk.appendingPathComponent("One.md").path), "A blocked batch trashes nothing")
        // A file open in another window blocks its folder too, and the check names what is blocked
        precondition(browser.trashBlocker(victims, protecting: [bulk.appendingPathComponent("Folder/Inside.md")])?.url == bulk.appendingPathComponent("Folder"), "The folder holding an open file is blocked")
        precondition(browser.trashBlocker(victims, protecting: [root.appendingPathComponent("Elsewhere.md")]) == nil, "Files open elsewhere don't block unrelated items")
        try browser.trash(victims, protecting: [])
        for name in ["One.md", "Two.md", "Three.md", "Folder"] { precondition(!fm.fileExists(atPath: bulk.appendingPathComponent(name).path), name) }
        precondition(browser.lastTrashed?.items.count == 4 && browser.lastTrashed?.summary == "4 items", "A folder and the file inside it count once")
        try browser.undoTrash()
        for name in ["One.md", "Two.md", "Three.md", "Folder/Inside.md"] { precondition(fm.fileExists(atPath: bulk.appendingPathComponent(name).path), "\(name) is restored") }
        precondition(browser.lastTrashed == nil)
        // A place taken in the meantime keeps that item in the Trash and says so
        try browser.trash([victims[0]], protecting: [])
        precondition(browser.lastTrashed?.summary == "“One”")
        try Data("new".utf8).write(to: bulk.appendingPathComponent("One.md"))
        do { try browser.undoTrash(); preconditionFailure() } catch FolderTrashError.occupied {}
        if let stuck = browser.lastTrashed?.items.first { try? fm.removeItem(at: stuck.trashed) }   // tidy the test's own leftover

        // Inside a project the desk shows only that project.
        browser.navigate(root.appendingPathComponent("Loose Notes"))
        precondition(same(browser.current, project), "Can't wander out of a project by navigating")
        browser.up()
        precondition(same(browser.current, project), "Up stops at the project")
        browser.navigate(project.appendingPathComponent("Characters"))
        precondition(browser.breadcrumbs.map(\.lastPathComponent) == ["Saltmarsh", "Characters"])
        browser.up()
        precondition(same(browser.current, project))

        // Cards: kinds come from the folder, and only inside a project
        let example = BrowserEntry(url: project.appendingPathComponent("Characters/Example Character.md"), isDirectory: false)
        let chapter = BrowserEntry(url: project.appendingPathComponent("Manuscript/Chapter 1.md"), isDirectory: false)
        precondition(browser.cardKind(of: example) == .character && browser.cardKind(of: chapter) == nil)

        // New items land in the right folders
        let mara = try browser.createProjectItem(.character, named: "Mara")
        precondition(mara.deletingLastPathComponent().lastPathComponent == "Characters")

        precondition(!browser.canManageCategories, "Categories belong to the writing folder, not to a project")

        // Leaving is an explicit choice
        browser.leaveProject()
        precondition(browser.projectURL == nil && same(browser.current, root))
        precondition(browser.cardKind(of: example) == nil, "Outside a project nothing is a card")
        precondition(!browser.isManuscript(manuscript) && browser.color(of: manuscript) == nil && !browser.isPinned(manuscript), "Manuscript defaults apply only inside its project")

        // Categories: real folders at the top of the writing folder, marked by a small hidden file
        precondition(browser.canManageCategories && browser.categories.isEmpty)
        let school = try browser.addCategory(named: "School")
        precondition(same(school.deletingLastPathComponent(), root) && CategoryFolder.isCategory(school), "A category is a folder with a marker")
        precondition(browser.categories.map(\.name) == ["School"])
        do { _ = try browser.addCategory(named: "School"); preconditionFailure() } catch FolderCreationError.exists {}
        do { _ = try browser.addCategory(named: "  "); preconditionFailure() } catch FolderCreationError.invalidName {}
        let notes = root.appendingPathComponent("Loose Notes")
        try browser.assign(notes, to: "School")
        let filedNotes = school.appendingPathComponent("Loose Notes")
        precondition(fm.fileExists(atPath: filedNotes.path) && !fm.fileExists(atPath: notes.path), "Filing moves a folder inside the category")
        precondition(browser.categoryID(of: BrowserEntry(url: filedNotes, isDirectory: true)) == "School")
        precondition(browser.categoryID(of: BrowserEntry(url: project, isDirectory: true, isProject: true)) == nil, "Projects aren't in categories")
        let ideas = root.appendingPathComponent("Ideas.md")
        try Data("An idea.\n".utf8).write(to: ideas)
        try browser.assign(ideas, to: "School")
        let filedIdeas = school.appendingPathComponent("Ideas.md")
        precondition(fm.fileExists(atPath: filedIdeas.path) && browser.categoryID(of: BrowserEntry(url: filedIdeas, isDirectory: false)) == "School", "Files move in too")
        precondition(FolderBrowser().categories.map(\.name) == ["School"], "Categories survive a relaunch, because they're on disk")
        try browser.assign(filedIdeas, to: nil)
        precondition(fm.fileExists(atPath: ideas.path) && browser.categoryID(of: BrowserEntry(url: ideas, isDirectory: false)) == nil, "Unfiling moves it back to the top")
        try browser.setCategoryColor("School", .blue)
        precondition(browser.categories[0].color == .blue && CategoryFolder.marker(in: school)?.color == .blue, "The color is kept in the folder")
        let work = try browser.addCategory(named: "Work")
        precondition(browser.categories.map(\.name) == ["School", "Work"], "A new category goes last")
        try browser.moveCategory("Work", by: -1)
        precondition(browser.categories.map(\.name) == ["Work", "School"] && FolderBrowser().categories.map(\.name) == ["Work", "School"], "The order is kept in the folders")
        browser.toggleCategory("School")
        let schoolwork = try browser.renameCategory("School", to: "Schoolwork")
        let schoolID = "Schoolwork"
        precondition(browser.category(withID: schoolID) != nil && browser.isCategoryFolded(schoolID) && !browser.isCategoryFolded("School"), "A renamed category keeps its fold")
        precondition(fm.fileExists(atPath: schoolwork.appendingPathComponent("Loose Notes").path) && CategoryFolder.marker(in: schoolwork)?.color == .blue, "…and what's in it")

        // New from a category's heading: made inside its folder, and a folded category opens to show it
        let essay = try browser.create(.file, named: "Essay", inCategory: schoolID)
        precondition(same(essay.deletingLastPathComponent(), schoolwork) && essay.lastPathComponent == "Essay.md" && fm.fileExists(atPath: essay.path))
        precondition(browser.categoryID(of: BrowserEntry(url: essay, isDirectory: false)) == schoolID && !browser.isCategoryFolded(schoolID))
        let untitled = try browser.createFolderToName(inCategory: schoolID)
        precondition(same(untitled.deletingLastPathComponent(), schoolwork) && browser.renaming == untitled && browser.selection == untitled, "A new folder waits for its name")
        let labReports = try browser.rename(BrowserEntry(url: untitled, isDirectory: true), to: "Lab Reports")
        browser.renaming = nil
        precondition(browser.categoryID(of: BrowserEntry(url: labReports, isDirectory: true)) == schoolID, "Naming it keeps it there")
        do { _ = try browser.create(.file, named: "Essay", inCategory: schoolID); preconditionFailure() } catch FolderCreationError.exists {}
        do { _ = try browser.create(.file, named: "Stray", inCategory: "no-such-category"); preconditionFailure() } catch FolderCreationError.noCategory {}
        precondition(!fm.fileExists(atPath: root.appendingPathComponent("Stray.md").path), "Nothing is made for a category that isn't there")
        // The marker is untrusted: anything unreadable is an empty marker, and the folder is still a category
        try Data("{not json".utf8).write(to: CategoryFolder.markerURL(in: work))
        precondition(CategoryFolder.marker(in: work) == CategoryMarker() && CategoryFolder.marker(in: root.appendingPathComponent("Archive-Missing")) == nil)
        browser.reload()
        precondition(browser.category(withID: "Work") != nil)

        // The Fiction Projects, Folders, and Files headings fold, and stay folded after a relaunch
        for id in browser.foldedSections { browser.toggleSection(id) }
        defer { UserDefaults.standard.removeObject(forKey: FolderBrowser.foldedSectionsKey) }
        browser.toggleSection("files")
        browser.toggleSection("projects")
        precondition(browser.isSectionFolded("files") && browser.isSectionFolded("projects") && !browser.isSectionFolded("folders"))
        precondition(FolderBrowser().foldedSections == ["files", "projects"], "Folded headings survive a relaunch")
        browser.toggleSection("projects")
        precondition(!browser.isSectionFolded("projects") && browser.isSectionFolded("files"), "Unfolding one leaves the others")
        _ = try browser.create(.file, named: "Loose Page", in: root)
        precondition(!browser.isSectionFolded("files"), "A new file opens the folded Files heading so it shows")
        browser.toggleSection("folders")
        _ = try browser.create(.file, named: "Another Page", in: root)
        precondition(browser.isSectionFolded("folders"), "…and leaves Folders alone")
        _ = try browser.createFolderToName(in: root)
        browser.renaming = nil
        precondition(!browser.isSectionFolded("folders"), "A new folder opens Folders")
        browser.toggleSection("files")
        _ = try browser.create(.file, named: "Filed Page", inCategory: schoolID)
        precondition(browser.isSectionFolded("files"), "A file made in a category doesn't unfold Files")
        browser.toggleSection("files")
        try browser.removeCategory("Work")
        precondition(browser.category(withID: "Work") == nil && fm.fileExists(atPath: work.path) && !CategoryFolder.isCategory(work), "Turning a category into a regular folder leaves the folder and what's in it")

        // Opening a file in a project brings the desk into it, and only once
        browser.enterProject(containing: mara)
        precondition(same(browser.projectURL, project))
        browser.navigate(project.appendingPathComponent("World"))
        browser.enterProject(containing: mara)
        precondition(same(browser.projectURL, project))

        // Convert back: same files, plain folder
        let before = try fm.contentsOfDirectory(atPath: project.path).filter { $0 != FictionProject.markerName }.sorted()
        try browser.convertToRegularFolder(project)
        precondition(browser.projectURL == nil && !FictionProject.isProject(project))
        let after = try fm.contentsOfDirectory(atPath: project.path).sorted()
        precondition(after == before)
        browser.navigate(root)
        precondition(same(browser.viewRoot, root) && browser.breadcrumbs.map(\.lastPathComponent) == [root.lastPathComponent])

        // Adopt a plain folder in place
        try browser.adoptAsProject(project, addStandardFolders: false)
        precondition(FictionProject.isProject(project))
        // A file from elsewhere: the desk offers its folder but never moves by itself, and a visit is never saved.
        let elsewhere = fm.temporaryDirectory.appendingPathComponent("quill-elsewhere-\(UUID())").standardizedFileURL
        try fm.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: elsewhere) }
        let loose = elsewhere.appendingPathComponent("Notes.md")
        try Data("Just some notes.\n".utf8).write(to: loose)
        browser.navigate(project, leavingProject: true)
        precondition(browser.isInProject(mara) && !browser.isInProject(loose) && !browser.isInProject(nil), "Project tools follow the file, not the desk")
        precondition(browser.isOutsideWritingFolder(loose) && !browser.isOutsideWritingFolder(mara), "Knows which files are outside the writing folder")
        let savedFolder = UserDefaults.standard.data(forKey: "writingFolder")
        precondition(savedFolder != nil)
        browser.follow(loose)
        precondition(same(browser.root, root) && browser.visiting == nil, "Opening a file from elsewhere doesn't move the desk")
        browser.visit(elsewhere)
        precondition(same(browser.root, elsewhere) && same(browser.current, elsewhere) && same(browser.writingFolder, root) && browser.visiting != nil, "Visiting shows the file's folder")
        precondition(UserDefaults.standard.data(forKey: "writingFolder") == savedFolder, "A visit never changes the saved writing folder")
        precondition(browser.projectURL == nil && !browser.canManageCategories, "No project or categories in a visited folder")
        browser.navigate(root)
        precondition(same(browser.current, elsewhere), "The desk stays inside a visited folder")
        let relaunchedMidVisit = FolderBrowser()
        precondition(same(relaunchedMidVisit.root, root) && relaunchedMidVisit.visiting == nil, "A relaunch returns to the writing folder")
        browser.follow(mara)
        precondition(browser.visiting == nil && same(browser.root, root) && same(browser.projectURL, project), "Back in the writing folder, the visit ends and the project is entered")
        browser.visit(elsewhere)
        browser.endVisit()
        precondition(browser.visiting == nil && same(browser.root, root) && same(browser.current, root), "Back to the writing folder on request")

        // A file from a project elsewhere: its home is the whole project, not the folder it happens to be in
        let away = try FictionProject.create(named: "Away", in: elsewhere, starterFiles: true)
        let awayChapter = away.appendingPathComponent("Manuscript/Chapter 1.md")
        browser.visitHome(of: awayChapter)
        precondition(same(browser.root, away) && same(browser.projectURL, away) && browser.isChapter(awayChapter), "The desk shows its project and chapters")
        browser.endVisit()
        browser.visitHome(of: loose)
        precondition(same(browser.root, elsewhere) && browser.projectURL == nil, "A file in no project still shows its folder")
        browser.endVisit()

        // No writing folder at all: the desk shows the open file's own folder, and setup stops asking
        browser.forgetWritingFolder()
        precondition(browser.writingFolder == nil && browser.root == nil && browser.current == nil && browser.entries.isEmpty, "Forgetting empties the desk")
        precondition(UserDefaults.standard.data(forKey: "writingFolder") == nil && browser.declinedWritingFolder, "…and is remembered")
        precondition(FolderBrowser().writingFolder == nil && FolderBrowser().declinedWritingFolder, "A relaunch has no writing folder and doesn't ask")
        precondition(fm.fileExists(atPath: mara.path) && fm.fileExists(atPath: loose.path), "No file is touched")
        browser.follow(loose)
        precondition(same(browser.root, elsewhere) && browser.visiting != nil, "With no writing folder the desk shows the file's folder")
        browser.follow(awayChapter)
        precondition(same(browser.projectURL, away), "…or its project")
        browser.endVisit()
        browser.follow(loose)
        let sibling = elsewhere.appendingPathComponent("Other.md")
        browser.follow(sibling)
        precondition(same(browser.root, elsewhere), "Another file in the same folder keeps it")
        let other = fm.temporaryDirectory.appendingPathComponent("quill-elsewhere-b-\(UUID())").standardizedFileURL
        try fm.createDirectory(at: other, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: other) }
        browser.follow(other.appendingPathComponent("Third.md"))
        precondition(same(browser.root, other), "A file in another folder moves the desk there")
        browser.declineWritingFolder()
        try browser.choose(root)
        precondition(same(browser.writingFolder, root) && browser.visiting == nil && same(browser.root, root) && !browser.declinedWritingFolder, "Choosing a folder again turns it all back on")
        precondition(UserDefaults.standard.data(forKey: "writingFolder") != nil)

        // Categories from before 1.0 wait in Sable's settings until the writer asks; then a snapshot, then real folders
        let legacyRoot = fm.temporaryDirectory.appendingPathComponent("quill-legacy-categories-\(UUID())").standardizedFileURL
        try fm.createDirectory(at: legacyRoot.appendingPathComponent("Biology"), withIntermediateDirectories: true)
        try fm.createDirectory(at: legacyRoot.appendingPathComponent("Work"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: legacyRoot) }
        try Data("Cells.\n".utf8).write(to: legacyRoot.appendingPathComponent("Biology/Cells.md"))
        try Data("Notes.\n".utf8).write(to: legacyRoot.appendingPathComponent("Notes.md"))
        var old = FolderCategories()
        let oldSchool = old.add(name: "School")!
        let oldWork = old.add(name: "Work")!
        old.setColor(oldSchool.id, .red)
        old.setCollapsed(oldSchool.id, true)
        old.assign(key: "Biology", to: oldSchool.id)
        old.assign(key: "Notes.md", to: oldSchool.id)
        old.assign(key: "Gone.md", to: oldWork.id)
        FolderCategoriesStore.save(old, for: legacyRoot)
        let legacy = FolderBrowser()
        try legacy.choose(legacyRoot)
        precondition(legacy.hasLegacyCategories && legacy.categories.isEmpty, "Old categories wait; nothing moves by itself")
        let plan = legacy.legacyConversionPlan()
        precondition(plan.map(\.folderName) == ["School", "Work 2"], "A name already used gets a number")
        precondition(plan[0].items.map(\.lastPathComponent) == ["Biology", "Notes.md"] && plan[1].items.isEmpty, "Items that are gone are skipped")
        FolderBrowser.safetySnapshot = nil
        do { try await legacy.convertLegacyCategories(); preconditionFailure() } catch FolderCreationError.noSnapshot {}
        precondition(fm.fileExists(atPath: legacyRoot.appendingPathComponent("Notes.md").path), "No snapshot, no moves")
        let snapshotted = SnapshotRecord()
        FolderBrowser.safetySnapshot = { _, files in snapshotted.files = files }
        defer { FolderBrowser.safetySnapshot = nil }
        try await legacy.convertLegacyCategories()
        precondition(Set(snapshotted.files.map(\.lastPathComponent)) == ["Cells.md", "Notes.md"], "Every file that moves is in the snapshot")
        let newSchool = legacyRoot.appendingPathComponent("School")
        precondition(fm.fileExists(atPath: newSchool.appendingPathComponent("Biology/Cells.md").path) && fm.fileExists(atPath: newSchool.appendingPathComponent("Notes.md").path), "Filed items move into their category's folder")
        precondition(legacy.categories.map(\.name) == ["School", "Work 2"] && legacy.categories[0].color == .red && legacy.isCategoryFolded("School"), "Order, color, and fold carry over")
        precondition(!legacy.hasLegacyCategories && FolderCategoriesStore.load(for: legacyRoot).isEmpty, "The old categories are forgotten once converted")
        precondition(!CategoryFolder.isCategory(legacyRoot.appendingPathComponent("Work")), "A folder that already had the name is left alone")
        var forgettable = FolderCategories()
        forgettable.add(name: "Hobbies")
        FolderCategoriesStore.save(forgettable, for: legacyRoot)
        try legacy.choose(legacyRoot)
        legacy.forgetLegacyCategories()
        precondition(!legacy.hasLegacyCategories && legacy.categories.map(\.name) == ["School", "Work 2"], "Forgetting moves and makes nothing")

        print("Passed: desk project mode (scoping, entering, leaving, follow-the-file, converting, adopting), categories as folders (filing moves, order, color, rename, new items made in one, converting the old ones), folding the desk's headings, and files from elsewhere (offered not forced, never saved, no writing folder).")
    }
}
