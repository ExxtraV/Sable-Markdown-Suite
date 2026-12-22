import SwiftUI
import AppKit
// The standalone checks compile Sources/QuillCore/Prose.swift beside this file instead of linking the module.
#if canImport(QuillCore)
import QuillCore
#endif

struct BrowserEntry: Identifiable, Sendable {
    var id: URL { url }
    let url: URL
    let isDirectory: Bool
    var modified: Date? = nil
    var isProject = false
    /// Set when the folder is a desk category (it holds `CategoryFolder.markerName`).
    var category: CategoryMarker? = nil
    var isCategory: Bool { category != nil }
    var name: String { url.lastPathComponent }
    /// The name as shown in the desk; Markdown and text extensions are noise when every file has one.
    var displayName: String {
        guard !isDirectory, FolderCreation.fileExtensions.contains(url.pathExtension.lowercased()) else { return name }
        return url.deletingPathExtension().lastPathComponent
    }
}

enum FileSort: String, CaseIterable, Sendable {
    case name, modified
    var title: String { self == .name ? "Name" : "Last modified" }
}

enum FolderListing {
    static func entries(at folder: URL) throws -> [BrowserEntry] {
        let urls = try FileManager.default.contentsOfDirectory(at: folder,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .isPackageKey, .contentModificationDateKey], options: [.skipsHiddenFiles])
        return try urls.compactMap { url in
            let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .isPackageKey, .contentModificationDateKey])
            guard values.isSymbolicLink != true, values.isPackage != true else { return nil }
            if values.isDirectory == true {
                let isProject = FictionProject.isProject(url)
                return BrowserEntry(url: url, isDirectory: true, modified: values.contentModificationDate, isProject: isProject,
                                    category: isProject ? nil : CategoryFolder.marker(in: url))
            }
            guard values.isRegularFile == true, MarkdownFileTypes.isMarkdownOrText(url) else { return nil }
            return BrowserEntry(url: url, isDirectory: false, modified: values.contentModificationDate)
        }.sorted {
            if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
}

extension FolderListing {
    static func sorted(_ entries: [BrowserEntry], by sort: FileSort, foldersFirst: Bool) -> [BrowserEntry] {
        entries.sorted { a, b in
            if foldersFirst && a.isDirectory != b.isDirectory { return a.isDirectory }
            if sort == .modified {
                let (x, y) = (a.modified ?? .distantPast, b.modified ?? .distantPast)
                if x != y { return x > y }
            }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    /// Finds folders and Markdown/text files anywhere beneath `root` whose names contain `query`.
    /// Prefix matches come first. Stops early when its task is cancelled.
    static func search(_ query: String, in root: URL, limit: Int = 200) -> [BrowserEntry] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty, let walker = FileManager.default.enumerator(at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        var found: [BrowserEntry] = []
        for case let url as URL in walker {
            if Task.isCancelled { return [] }
            guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]) else { continue }
            if values.isSymbolicLink == true { walker.skipDescendants(); continue }
            let isDirectory = values.isDirectory == true
            if !isDirectory {
                guard values.isRegularFile == true, MarkdownFileTypes.isMarkdownOrText(url) else { continue }
            }
            let title = isDirectory ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent
            guard title.range(of: needle, options: options) != nil else { continue }
            found.append(BrowserEntry(url: url, isDirectory: isDirectory, modified: values.contentModificationDate, isProject: isDirectory && FictionProject.isProject(url)))
            if found.count >= limit { break }
        }
        func rank(_ entry: BrowserEntry) -> Int {
            let title = entry.isDirectory ? entry.name : entry.url.deletingPathExtension().lastPathComponent
            return title.range(of: needle, options: options.union(.anchored)) != nil ? 0 : 1
        }
        return found.sorted {
            let (x, y) = (rank($0), rank($1))
            if x != y { return x < y }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    /// Words, ignoring front matter, `<!-- -->` notes, and stray Markdown punctuation such as "---" or "#".
    static func wordCount(in text: String) -> Int { Prose.wordCount(text) }
}

struct FileWords: Sendable {
    let words: Int
    let modified: Date?
}

enum NewItemKind: Sendable {
    case file, folder
    var title: String { self == .file ? "New File" : "New Folder" }
}

enum FolderCreationError: LocalizedError {
    case invalidName, exists(String), noCategory, noSnapshot
    var errorDescription: String? {
        switch self {
        case .invalidName: return "Names can’t be empty, start with a period, or contain “/” or “:”."
        case let .exists(name): return "“\(name)” already exists in this folder."
        case .noCategory: return "Categories live at the top of your writing folder. Go back there to add something to one."
        case .noSnapshot: return "Sable couldn’t save a snapshot first, so nothing was moved."
        }
    }
}

enum FolderCreation {
    static let fileExtensions = MarkdownFileTypes.allExtensions

    /// The final on-disk name, or nil if it can't be used. Files without a Markdown/text extension get ".md".
    static func fileName(for raw: String, kind: NewItemKind) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/"), !name.contains(":") else { return nil }
        guard kind == .file, !fileExtensions.contains((name as NSString).pathExtension.lowercased()) else { return name }
        return name + ".md"
    }

    static func create(_ kind: NewItemKind, named raw: String, in folder: URL) throws -> URL {
        guard let name = fileName(for: raw, kind: kind) else { throw FolderCreationError.invalidName }
        let url = folder.appendingPathComponent(name, isDirectory: kind == .folder)
        guard !FileManager.default.fileExists(atPath: url.path) else { throw FolderCreationError.exists(name) }
        switch kind {
        case .file: try Data().write(to: url, options: .withoutOverwriting)
        case .folder: try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        }
        return url
    }

    /// "Untitled Folder", or "Untitled Folder 2", "3"… when something in `folder` already has that name
    /// (compared without regard to case, so it holds on any volume).
    static func untitledFolderName(in folder: URL) -> String {
        let taken = Set(((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).map { $0.lowercased() })
        var name = "Untitled Folder"
        var number = 2
        while taken.contains(name.lowercased()) { name = "Untitled Folder \(number)"; number += 1 }
        return name
    }
}

enum FolderMoveError: LocalizedError {
    case outsideRoot, intoItself(String), exists(String)
    var errorDescription: String? {
        switch self {
        case .outsideRoot: return "Only items inside your writing folder can be moved here."
        case let .intoItself(name): return "“\(name)” can’t be moved into itself."
        case let .exists(name): return "The destination already has an item named “\(name)”."
        }
    }
}

enum FolderMove {
    /// True when `child` is `parent` or lies anywhere beneath it.
    static func isInside(_ child: URL, of parent: URL) -> Bool {
        let base = parent.standardizedFileURL.pathComponents
        let path = child.standardizedFileURL.pathComponents
        return path.count >= base.count && Array(path.prefix(base.count)) == base
    }

    /// Moves items into `folder` (all inside `root`), validating every item before touching the disk
    /// so a bad one can't leave a half-finished move. Returns the (old, new) pairs actually moved.
    static func perform(_ urls: [URL], into folder: URL, root: URL) throws -> [(from: URL, to: URL)] {
        guard isInside(folder, of: root) else { throw FolderMoveError.outsideRoot }
        var plan: [(from: URL, to: URL)] = []
        for url in urls {
            guard isInside(url, of: root), url.standardizedFileURL != root.standardizedFileURL else { throw FolderMoveError.outsideRoot }
            if url.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL { continue }
            if isInside(folder, of: url) { throw FolderMoveError.intoItself(url.lastPathComponent) }
            let destination = folder.appendingPathComponent(url.lastPathComponent)
            if FileManager.default.fileExists(atPath: destination.path) { throw FolderMoveError.exists(url.lastPathComponent) }
            plan.append((url, destination))
        }
        for move in plan { try coordinatedMove(from: move.from, to: move.to) }
        return plan
    }

    /// Coordinated so whoever has the file open is told it moved and follows it. Sable's own documents answer that on
    /// the main thread, so a move made there would wait for them forever: they are moved along with the file instead.
    static func coordinatedMove(from: URL, to: URL) throws {
        guard Thread.isMainThread else { return try coordinate(from: from, to: to) }
        try MainActor.assumeIsolated { try moveWithOpenDocuments(from: from, to: to) }
    }

    /// Takes the open documents at `from` (or inside it) out of macOS's file tracking for the length of the move, then
    /// points them at the new place and puts them back. A failed move leaves them as they were. Unsaved words stay in
    /// the document, and its next save goes to the new place.
    @MainActor private static func moveWithOpenDocuments(from: URL, to: URL) throws {
        let open = NSFileCoordinator.filePresenters.compactMap { $0 as? NSDocument }.filter { document in
            document.fileURL.map { isInside($0, of: from) } ?? false
        }
        for document in open { NSFileCoordinator.removeFilePresenter(document) }
        defer {
            for document in open {
                // Setting `fileURL` may have registered the document already; once is enough.
                NSFileCoordinator.removeFilePresenter(document)
                NSFileCoordinator.addFilePresenter(document)
            }
        }
        try coordinate(from: from, to: to)
        for document in open {
            guard let old = document.fileURL else { continue }
            document.fileURL = rewrite(old, moves: [(from, to)])
            for controller in document.windowControllers { controller.synchronizeWindowTitleWithDocumentName() }
        }
    }

    private static func coordinate(from: URL, to: URL) throws {
        var coordinationError: NSError?
        var moveError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: from, options: .forMoving,
                                                          writingItemAt: to, options: .forReplacing, error: &coordinationError) { source, destination in
            do { try FileManager.default.moveItem(at: source, to: destination) } catch { moveError = error }
        }
        if let failure = coordinationError ?? moveError { throw failure }
    }

    /// Where `url` ends up after `moves`, if it sits inside something that moved.
    static func rewrite(_ url: URL, moves: [(from: URL, to: URL)]) -> URL {
        for move in moves where isInside(url, of: move.from) {
            let relative = url.standardizedFileURL.pathComponents.dropFirst(move.from.standardizedFileURL.pathComponents.count)
            return relative.reduce(move.to) { $0.appendingPathComponent($1) }
        }
        return url
    }
}

/// An open document and the file it belongs to.
extension NSDocument {
    /// Points the document at another file, or none. A document is known to macOS's file tracking by the file it was
    /// opened with, and setting `fileURL` doesn't change that, so it registers again: otherwise it would miss its new
    /// file being renamed or moved (and call it deleted) and follow its old file instead, saving the words over that one.
    func track(_ url: URL?) {
        fileURL = url
        NSFileCoordinator.removeFilePresenter(self)
        NSFileCoordinator.addFilePresenter(self)
    }

    /// Lets go of a file that landed in the Trash. macOS can refuse Sable a file another program put there: the first
    /// word typed then brings up its "locked" alert, and Cancel there takes the word back. With no file the words are an
    /// unsaved draft, which macOS keeps a recovery copy of, and nothing is ever saved into the Trash.
    func letGoOfFile() {
        track(nil)
        fileModificationDate = nil
        for controller in windowControllers { controller.synchronizeWindowTitleWithDocumentName() }
    }

    /// Moves a file that was let go of from the Trash back to `place`, and saves any newer words to it. If macOS refuses
    /// the move, the words are written to `place` instead, and the file in the Trash is left as it is. Never replaces a
    /// file that has since taken the place.
    func putBack(from trashed: URL, to place: URL, completion: @escaping (Error?) -> Void) {
        let folder = place.deletingLastPathComponent(), type = fileType ?? "net.daringfireball.markdown"
        guard FileManager.default.fileExists(atPath: folder.path) else {
            completion(CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "The folder “\(folder.lastPathComponent)” isn’t there any more. Use Save As… to choose where the file goes."]))
            return
        }
        do {
            try FolderMove.coordinatedMove(from: trashed, to: place)
        } catch {
            guard !FileManager.default.fileExists(atPath: place.path) else { return completion(error) }
            save(to: place, ofType: type, for: .saveAsOperation) { [weak self] error in
                if error == nil { self?.track(place) }
                completion(error)
            }
            return
        }
        track(place)
        fileModificationDate = (try? place.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        for controller in windowControllers { controller.synchronizeWindowTitleWithDocumentName() }
        guard isDocumentEdited else { return completion(nil) }
        save(to: place, ofType: type, for: .saveOperation, completionHandler: completion)
    }
}

enum FolderRename {
    /// The destination for a rename. Files keep their extension unless a supported one was typed.
    static func destination(for url: URL, isDirectory: Bool, name raw: String) throws -> URL {
        guard let clean = FolderCreation.fileName(for: raw, kind: .folder) else { throw FolderCreationError.invalidName }
        var name = clean
        if !isDirectory {
            let typed = (clean as NSString).pathExtension.lowercased()
            if !FolderCreation.fileExtensions.contains(typed) { name = url.pathExtension.isEmpty ? clean : clean + "." + url.pathExtension }
        }
        let destination = url.deletingLastPathComponent().appendingPathComponent(name, isDirectory: isDirectory)
        let onlyCaseChanged = name.lowercased() == url.lastPathComponent.lowercased()
        if destination.standardizedFileURL != url.standardizedFileURL, !onlyCaseChanged,
           FileManager.default.fileExists(atPath: destination.path) { throw FolderCreationError.exists(name) }
        return destination
    }

    /// Renames in place and returns the new location (unchanged if the name is the same).
    static func perform(_ url: URL, isDirectory: Bool, name raw: String) throws -> URL {
        let target = try destination(for: url, isDirectory: isDirectory, name: raw)
        if target.lastPathComponent == url.lastPathComponent { return url }
        try FolderMove.coordinatedMove(from: url, to: target)
        return target
    }
}

enum FolderTrashError: LocalizedError {
    case inUse(String), occupied(String)
    var errorDescription: String? {
        switch self {
        case let .inUse(name): return "“\(name)” is open. Switch to another file first."
        case let .occupied(name): return "Something named “\(name)” is already where this belongs."
        }
    }
}

struct TrashedItem: Equatable, Sendable {
    let name: String
    let original: URL
    let trashed: URL
}

/// Everything moved to the Trash in one go, so a single Undo brings all of it back.
struct TrashBatch: Equatable, Sendable {
    var items: [TrashedItem]
    var summary: String { items.count == 1 ? "“\(items[0].name)”" : "\(items.count) items" }
}

/// The words the writer chose for each color ("Draft", "Revised"…), shared by every folder.
enum ColorLabels {
    private static let key = "colorLabels"
    static func load(defaults: UserDefaults = .standard) -> [MarkColor: String] {
        guard let data = defaults.data(forKey: key), let raw = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return Dictionary(uniqueKeysWithValues: raw.compactMap { pair in MarkColor(rawValue: pair.key).map { ($0, pair.value) } })
    }
    static func save(_ labels: [MarkColor: String], defaults: UserDefaults = .standard) {
        let raw = Dictionary(uniqueKeysWithValues: labels.map { ($0.key.rawValue, $0.value) })
        defaults.set(try? JSONEncoder().encode(raw), forKey: key)
    }
}

struct BrowserRow: Identifiable {
    let entry: BrowserEntry
    let depth: Int
    var id: URL { entry.url }
}

enum MarkColor: String, CaseIterable, Codable, Sendable {
    case red, orange, yellow, green, blue, purple, gray
    var name: String { rawValue.capitalized }
    var color: Color {
        switch self {
        case .red: return Color(nsColor: .systemRed)
        case .orange: return Color(nsColor: .systemOrange)
        case .yellow: return Color(nsColor: .systemYellow)
        case .green: return Color(nsColor: .systemGreen)
        case .blue: return Color(nsColor: .systemBlue)
        case .purple: return Color(nsColor: .systemPurple)
        case .gray: return Color(nsColor: .systemGray)
        }
    }
    /// A full-color swatch; menus draw template symbols monochrome, so this is a real image.
    var swatch: NSImage {
        let nsColor: NSColor = {
            switch self {
            case .red: return .systemRed
            case .orange: return .systemOrange
            case .yellow: return .systemYellow
            case .green: return .systemGreen
            case .blue: return .systemBlue
            case .purple: return .systemPurple
            case .gray: return .systemGray
            }
        }()
        let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            nsColor.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
        image.isTemplate = false
        return image
    }
}

enum MarkFilter: Hashable, Sendable {
    case pinned
    case color(MarkColor)
}

/// Colors and pins for files and folders, stored by path relative to the writing
/// folder so they stay put if the writing folder itself is moved or re-chosen.
struct FolderMarks: Codable, Equatable, Sendable {
    var colors: [String: MarkColor] = [:]
    var pinned: Set<String> = []
    var isEmpty: Bool { colors.isEmpty && pinned.isEmpty }
    var usedColors: [MarkColor] { MarkColor.allCases.filter { color in colors.values.contains(color) } }

    static func key(for url: URL, in root: URL) -> String? {
        let base = root.standardizedFileURL.pathComponents
        let path = url.standardizedFileURL.pathComponents
        guard path.count > base.count, Array(path.prefix(base.count)) == base else { return nil }
        return path.dropFirst(base.count).joined(separator: "/")
    }
    /// Where a stored path ends up after items move (a moved folder carries everything inside it).
    static func rewrite(_ key: String, moves: [(from: URL, to: URL)], root: URL) -> String {
        for move in moves {
            guard let old = FolderMarks.key(for: move.from, in: root), let new = FolderMarks.key(for: move.to, in: root) else { continue }
            if key == old { return new }
            if key.hasPrefix(old + "/") { return new + key.dropFirst(old.count) }
        }
        return key
    }
    /// Carries colors and pins along when items (or whole folders) move.
    func remapped(moves: [(from: URL, to: URL)], root: URL) -> FolderMarks {
        var result = FolderMarks()
        for (key, color) in colors { result.colors[FolderMarks.rewrite(key, moves: moves, root: root)] = color }
        result.pinned = Set(pinned.map { FolderMarks.rewrite($0, moves: moves, root: root) })
        return result
    }
    func keys(matching filter: MarkFilter) -> [String] {
        switch filter {
        case .pinned: return pinned.sorted()
        case let .color(color): return colors.filter { $0.value == color }.map(\.key).sorted()
        }
    }
}

/// Categories as Sable kept them before 1.0: named groups stored only in Sable's settings, with assignments by path.
/// Nothing new is written this way. They are read so `FolderBrowser.convertLegacyCategories()` can turn them into
/// real folders (see `CategoryFolder`), and forgotten once converted.
struct FolderCategory: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var color: MarkColor? = nil
    var collapsed = false
}

struct FolderCategories: Codable, Equatable, Sendable {
    var list: [FolderCategory] = []
    var assignments: [String: String] = [:]
    var isEmpty: Bool { list.isEmpty }
    static let maxNameLength = 40

    static func cleanName(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : String(name.prefix(maxNameLength))
    }
    func isNameTaken(_ name: String, excluding id: String? = nil) -> Bool {
        list.contains { $0.id != id && $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
    }
    func category(withID id: String?) -> FolderCategory? { id.flatMap { id in list.first { $0.id == id } } }
    /// The category an item belongs to, ignoring assignments to categories that no longer exist.
    func categoryID(forKey key: String) -> String? { assignments[key].flatMap { id in list.contains { $0.id == id } ? id : nil } }
    func members(of id: String) -> [String] { assignments.filter { $0.value == id }.map(\.key).sorted() }

    @discardableResult
    mutating func add(name raw: String) -> FolderCategory? {
        guard let name = FolderCategories.cleanName(raw), !isNameTaken(name) else { return nil }
        let category = FolderCategory(id: UUID().uuidString, name: name)
        list.append(category)
        return category
    }
    @discardableResult
    mutating func rename(_ id: String, to raw: String) -> Bool {
        guard let name = FolderCategories.cleanName(raw), !isNameTaken(name, excluding: id), let index = list.firstIndex(where: { $0.id == id }) else { return false }
        list[index].name = name
        return true
    }
    /// Removing a category never touches its folders and files; they simply go back to the ordinary list.
    mutating func delete(_ id: String) {
        list.removeAll { $0.id == id }
        assignments = assignments.filter { $0.value != id }
    }
    mutating func move(_ id: String, by offset: Int) {
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        let target = min(max(0, index + offset), list.count - 1)
        guard target != index else { return }
        list.insert(list.remove(at: index), at: target)
    }
    mutating func assign(key: String, to id: String?) {
        if let id, list.contains(where: { $0.id == id }) { assignments[key] = id } else { assignments[key] = nil }
    }
    mutating func setCollapsed(_ id: String, _ collapsed: Bool) {
        if let index = list.firstIndex(where: { $0.id == id }) { list[index].collapsed = collapsed }
    }
    mutating func setColor(_ id: String, _ color: MarkColor?) {
        if let index = list.firstIndex(where: { $0.id == id }) { list[index].color = color }
    }
    func remapped(moves: [(from: URL, to: URL)], root: URL) -> FolderCategories {
        var result = self
        result.assignments = [:]
        for (key, id) in assignments { result.assignments[FolderMarks.rewrite(key, moves: moves, root: root)] = id }
        return result
    }
}

enum FolderCategoriesStore {
    private static let defaultsKey = "folderCategories"
    static func load(for root: URL, defaults: UserDefaults = .standard) -> FolderCategories {
        all(defaults)[root.standardizedFileURL.path] ?? FolderCategories()
    }
    static func save(_ categories: FolderCategories, for root: URL, defaults: UserDefaults = .standard) {
        var everything = all(defaults)
        everything[root.standardizedFileURL.path] = categories.isEmpty ? nil : categories
        defaults.set(try? JSONEncoder().encode(everything), forKey: defaultsKey)
    }
    private static func all(_ defaults: UserDefaults) -> [String: FolderCategories] {
        guard let data = defaults.data(forKey: defaultsKey) else { return [:] }
        return (try? JSONDecoder().decode([String: FolderCategories].self, from: data)) ?? [:]
    }
}

/// What a category folder's hidden marker file holds. Small, plain JSON, and optional: a folder with an empty or
/// unreadable marker is still a category, just one with no color and no saved place in the order.
struct CategoryMarker: Codable, Equatable, Sendable {
    var color: MarkColor? = nil
    var order: Int? = nil
}

/// A category on the desk is an ordinary folder at the top of the writing folder, holding `markerName`. Filing a file
/// or folder under it moves the item inside, so Finder, iCloud, and other Macs see the same grouping Sable does.
enum CategoryFolder {
    static let markerName = ".sable-category.json"
    private static let maxMarkerSize = 16_384

    static func markerURL(in folder: URL) -> URL { folder.appendingPathComponent(markerName) }
    static func isCategory(_ folder: URL) -> Bool { FileManager.default.fileExists(atPath: markerURL(in: folder).path) }
    /// The folder's marker, or nil when it isn't a category. The file is untrusted: anything unreadable counts as empty.
    static func marker(in folder: URL) -> CategoryMarker? {
        let url = markerURL(in: folder)
        guard let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int else { return nil }
        guard size <= maxMarkerSize, let data = try? Data(contentsOf: url) else { return CategoryMarker() }
        return (try? JSONDecoder().decode(CategoryMarker.self, from: data)) ?? CategoryMarker()
    }
    static func write(_ marker: CategoryMarker, in folder: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(marker).write(to: markerURL(in: folder), options: .atomic)
    }
    /// A new, empty category folder. A name already used in the writing folder is refused rather than taken over.
    static func create(named raw: String, in root: URL, order: Int) throws -> URL {
        guard let name = FolderCreation.fileName(for: raw, kind: .folder) else { throw FolderCreationError.invalidName }
        let url = root.appendingPathComponent(name, isDirectory: true)
        guard !FileManager.default.fileExists(atPath: url.path) else { throw FolderCreationError.exists(name) }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        try write(CategoryMarker(order: order), in: url)
        return url
    }
    /// Stops the folder being a category. Only the marker goes; the folder and everything in it stay.
    static func unmark(_ folder: URL) throws {
        let url = markerURL(in: folder)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }
    /// "School", or "School 2", "3"… when the writing folder already has something by that name.
    static func freeName(for raw: String, in root: URL) -> String? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let base = String(cleaned.drop { $0 == "." })
        guard !base.isEmpty else { return nil }
        let taken = Set(((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []).map { $0.lowercased() })
        var name = base
        var number = 2
        while taken.contains(name.lowercased()) { name = "\(base) \(number)"; number += 1 }
        return name
    }
}

/// A category as the desk shows it: its folder, and what its marker says.
struct DeskCategory: Identifiable, Equatable, Sendable {
    let url: URL
    var marker: CategoryMarker
    var id: String { url.lastPathComponent }
    var name: String { url.lastPathComponent }
    var color: MarkColor? { marker.color }
}

enum FolderMarksStore {
    private static let defaultsKey = "folderMarks"
    static func load(for root: URL, defaults: UserDefaults = .standard) -> FolderMarks {
        all(defaults)[root.standardizedFileURL.path] ?? FolderMarks()
    }
    static func save(_ marks: FolderMarks, for root: URL, defaults: UserDefaults = .standard) {
        var everything = all(defaults)
        everything[root.standardizedFileURL.path] = marks.isEmpty ? nil : marks
        defaults.set(try? JSONEncoder().encode(everything), forKey: defaultsKey)
    }
    private static func all(_ defaults: UserDefaults) -> [String: FolderMarks] {
        guard let data = defaults.data(forKey: defaultsKey) else { return [:] }
        return (try? JSONDecoder().decode([String: FolderMarks].self, from: data)) ?? [:]
    }
}

@MainActor
final class FolderBrowser: ObservableObject {
    /// The top of what the desk shows: the writing folder, or a folder visited for this session (see `visit`).
    @Published private(set) var root: URL?
    /// The folder saved as the writing folder, if any. Only `choose` and `forgetWritingFolder` change it.
    @Published private(set) var writingFolder: URL?
    /// A folder the desk is showing for this session only, because the open file isn't in the writing folder
    /// (or there is no writing folder). Never saved: quitting Sable returns the desk to the writing folder.
    @Published private(set) var visiting: URL?
    /// True once the writer chose to work without a writing folder, so setup doesn't come back.
    @Published private(set) var declinedWritingFolder = UserDefaults.standard.bool(forKey: FolderBrowser.declinedKey)
    @Published private(set) var current: URL? { didSet { updateProject() } }
    /// The Fiction Project being viewed, if any. Inside one, the desk shows only that project.
    @Published private(set) var projectURL: URL?
    @Published private(set) var project: FictionProject?
    /// The project's Manuscript folder: the file writers use most, so it is always pinned and red by default.
    @Published private(set) var manuscriptURL: URL?
    @Published private(set) var entries: [BrowserEntry] = []
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    @Published private(set) var expanded: Set<URL> = []
    @Published private(set) var children: [URL: [BrowserEntry]] = [:]
    @Published private(set) var loadingFolders: Set<URL> = []
    @Published private(set) var folderErrors: [URL: String] = [:]
    @Published private(set) var marks = FolderMarks()
    /// The writing folder's categories, in the writer's order. Anywhere else the desk has none, and a category folder
    /// shows as the ordinary folder it is.
    @Published private(set) var categories: [DeskCategory] = []
    /// Categories from before 1.0, waiting to become folders (see `convertLegacyCategories`).
    @Published private(set) var legacyCategories = FolderCategories()
    @Published var filter: MarkFilter?
    /// The keyboard cursor and range anchor. Setting it on its own selects just that item.
    @Published var selection: URL? {
        didSet { if !extendingSelection { selectedURLs = selection.map { [$0] } ?? []; rangeCursor = nil } }
    }
    /// Everything currently selected: ⌘-click adds or removes, ⇧-click or ⇧-arrows extend a range.
    @Published private(set) var selectedURLs: Set<URL> = []
    private var extendingSelection = false
    private var rangeCursor: URL?
    /// What the list shows right now, in order. The view records it so ranges know what lies between two rows.
    private(set) var displayed: [BrowserEntry] = []
    @Published var renaming: URL?
    @Published private(set) var searchResults: [BrowserEntry] = []
    @Published private(set) var searching = false
    @Published private(set) var wordCounts: [URL: FileWords] = [:]
    @Published private(set) var lastTrashed: TrashBatch?
    /// Counts renames and moves made here, so open cards and the reference pane can follow their files at once.
    @Published private(set) var movesMade = 0
    @Published private(set) var colorLabels: [MarkColor: String] = ColorLabels.load()
    @Published var sort = FileSort(rawValue: UserDefaults.standard.string(forKey: "fileSort") ?? "") ?? .name {
        didSet { UserDefaults.standard.set(sort.rawValue, forKey: "fileSort") }
    }
    @Published var foldersFirst = UserDefaults.standard.object(forKey: "foldersFirst") as? Bool ?? true {
        didSet { UserDefaults.standard.set(foldersFirst, forKey: "foldersFirst") }
    }
    /// The desk's headings folded away (Fiction Projects, Folders, Files), by section id. Kept across launches.
    @Published private(set) var foldedSections = Set(UserDefaults.standard.stringArray(forKey: FolderBrowser.foldedSectionsKey) ?? [])
    static let foldedSectionsKey = "deskFoldedSections"
    private var searchTask: Task<Void, Never>?
    private var countingWords: Set<URL> = []
    private var trashNoticeTask: Task<Void, Never>?

    var visibleEntries: [BrowserRow] {
        func ordered(_ entries: [BrowserEntry], parent: URL?) -> [BrowserEntry] {
            // The Manuscript folder keeps the order the writer gave their chapters, whatever the desk's sort says.
            if let parent, let order = project?.chapterOrder, isManuscript(parent) || chapterPath(of: parent) != nil {
                let prefix = chapterPath(of: parent).map { $0 + "/" } ?? ""
                let byPath = Dictionary(entries.map { (prefix + $0.name, $0) }, uniquingKeysWith: { first, _ in first })
                return ManuscriptStats.arranged(Array(byPath.keys), order: order).compactMap { byPath[$0] }
            }
            let sorted = FolderListing.sorted(entries, by: sort, foldersFirst: foldersFirst)
            let arranged = (marks.pinned.isEmpty && manuscriptURL == nil) ? sorted : sorted.filter(isPinned) + sorted.filter { !isPinned($0.url) }
            // Fiction projects are listed on their own, apart from ordinary folders.
            return arranged.contains(where: \.isProject) ? arranged.filter(\.isProject) + arranged.filter { !$0.isProject } : arranged
        }
        let categoryFolders = Set(categories.map { $0.url.standardizedFileURL.path })
        func flatten(_ entries: [BrowserEntry], depth: Int, parent: URL?) -> [BrowserRow] {
            ordered(entries, parent: parent).flatMap { entry -> [BrowserRow] in
                // A category's folder isn't a row of its own: what's inside it is listed at the top, under its heading.
                if depth == 0 && categoryFolders.contains(entry.url.standardizedFileURL.path) {
                    return flatten(children[entry.url] ?? [], depth: 0, parent: entry.url)
                }
                let row = BrowserRow(entry: entry, depth: depth)
                guard entry.isDirectory, expanded.contains(entry.url) else { return [row] }
                return [row] + flatten(children[entry.url] ?? [], depth: depth + 1, parent: entry.url)
            }
        }
        return flatten(entries, depth: 0, parent: current)
    }
    private func isPinned(_ entry: BrowserEntry) -> Bool { isPinned(entry.url) }

    /// The topmost folder the desk shows: the project when inside one, otherwise the writing folder.
    var viewRoot: URL? { projectURL ?? root }

    private func updateProject() {
        guard let root, let current, let found = FictionProject.projectRoot(containing: current, within: root) else {
            projectURL = nil; project = nil; manuscriptURL = nil
            return
        }
        projectURL = found
        project = FictionProject.load(found)
        refreshManuscript()
    }

    /// Looked up once per change rather than once per row.
    private func refreshManuscript() {
        manuscriptURL = projectURL.map { FictionProject.folder(for: .chapter, in: $0).standardizedFileURL }
    }
    /// Saves the chapter order and word goal to the project, then re-reads it.
    func setChapterOrder(_ names: [String]) throws {
        guard let projectURL else { throw FictionProjectError.notProject }
        try FictionProject.setChapterOrder(names, in: projectURL)
        project = FictionProject.load(projectURL)
    }
    func setWordGoal(_ goal: Int?) throws {
        guard let projectURL else { throw FictionProjectError.notProject }
        try FictionProject.setWordGoal(goal, in: projectURL)
        project = FictionProject.load(projectURL)
    }
    func isManuscript(_ url: URL) -> Bool {
        guard let manuscriptURL else { return false }
        return url.standardizedFileURL.path == manuscriptURL.path
    }

    /// Folders from the top of the view (the project, or the writing folder) down to the one being viewed.
    var breadcrumbs: [URL] {
        guard let top = viewRoot, let current else { return [] }
        var trail = [current]
        while let last = trail.last, last.standardizedFileURL != top.standardizedFileURL {
            let parent = last.deletingLastPathComponent()
            if parent.standardizedFileURL == last.standardizedFileURL { break }
            trail.append(parent)
        }
        return trail.reversed()
    }

    func color(of url: URL) -> MarkColor? {
        guard let root, let key = FolderMarks.key(for: url, in: root) else { return nil }
        return marks.colors[key] ?? (isManuscript(url) ? .red : nil)
    }
    func isPinned(_ url: URL) -> Bool {
        if isManuscript(url) { return true }
        guard let root, let key = FolderMarks.key(for: url, in: root) else { return false }
        return marks.pinned.contains(key)
    }
    func setColor(_ color: MarkColor?, for url: URL) {
        guard let root, let key = FolderMarks.key(for: url, in: root) else { return }
        marks.colors[key] = color
        commitMarks(root)
    }
    func togglePin(_ url: URL) {
        guard let root, let key = FolderMarks.key(for: url, in: root) else { return }
        if marks.pinned.contains(key) { marks.pinned.remove(key) } else { marks.pinned.insert(key) }
        commitMarks(root)
    }
    private func commitMarks(_ root: URL) {
        FolderMarksStore.save(marks, for: root)
        // A filter with nothing left to show would strand the user in an empty list.
        if let filter, marks.keys(matching: filter).isEmpty { self.filter = nil }
    }
    /// Marked items that still exist, folders first, for the current filter.
    func markedEntries(matching filter: MarkFilter) -> [BrowserEntry] {
        guard let root else { return [] }
        return marks.keys(matching: filter).compactMap { key in
            let url = key.split(separator: "/").reduce(root) { $0.appendingPathComponent(String($1)) }
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return nil }
            return BrowserEntry(url: url, isDirectory: isDirectory.boolValue, isProject: isDirectory.boolValue && FictionProject.isProject(url))
        }.sorted {
            if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
    func collapseAll() { expanded = [] }

    // MARK: Color labels
    func label(for color: MarkColor) -> String {
        let custom = colorLabels[color]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return custom.isEmpty ? color.name : custom
    }
    func setLabel(_ text: String, for color: MarkColor) {
        colorLabels[color] = text.isEmpty ? nil : text
        ColorLabels.save(colorLabels)
    }

    // MARK: Word counts (computed on demand, cached until the file changes)
    func loadWordCount(for entry: BrowserEntry) {
        guard !entry.isDirectory, !countingWords.contains(entry.url) else { return }
        if let cached = wordCounts[entry.url], cached.modified == entry.modified { return }
        countingWords.insert(entry.url)
        let url = entry.url, modified = entry.modified
        Task {
            let words = await Task.detached(priority: .utility) { () -> Int? in
                guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 4_000_000,
                      let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
                return FolderListing.wordCount(in: text)
            }.value
            countingWords.remove(url)
            if let words { wordCounts[url] = FileWords(words: words, modified: modified) }
        }
    }

    // MARK: Search (whole focused folder, including collapsed subfolders)
    func updateSearch(_ query: String) {
        searchTask?.cancel()
        guard let current, !query.trimmingCharacters(in: .whitespaces).isEmpty else {
            searchResults = []; searching = false
            return
        }
        searching = true
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            let results = await Task.detached(priority: .userInitiated) { FolderListing.search(query, in: current) }.value
            guard !Task.isCancelled else { return }
            searchResults = results
            searching = false
        }
    }

    // MARK: Rename
    @discardableResult
    func rename(_ entry: BrowserEntry, to name: String) throws -> URL {
        let target = try FolderRename.perform(entry.url, isDirectory: entry.isDirectory, name: name)
        guard target != entry.url, let root else { return target }
        movesMade += 1
        let moves = [(from: entry.url, to: target)]
        marks = marks.remapped(moves: moves, root: root)
        FolderMarksStore.save(marks, for: root)
        if !legacyCategories.isEmpty {
            legacyCategories = legacyCategories.remapped(moves: moves, root: root)
            FolderCategoriesStore.save(legacyCategories, for: root)
        }
        expanded = Set(expanded.map { FolderMove.rewrite($0, moves: moves) })
        if selection == entry.url { selection = target }
        // A renamed chapter keeps its place in the manuscript.
        if projectURL != nil, let order = project?.chapterOrder, let old = chapterPath(of: entry.url), let new = chapterPath(of: target) {
            let renamed = ManuscriptStats.renaming(old, to: new, in: order)
            if renamed != order { try? setChapterOrder(renamed) }
        }
        reload()
        return target
    }

    // MARK: Selection
    func recordDisplayed(_ entries: [BrowserEntry]) { displayed = entries }
    var selectedEntries: [BrowserEntry] { displayed.filter { selectedURLs.contains($0.url) } }

    /// A click with the modifier keys held: ⌘ toggles one item, ⇧ selects the range from the anchor, plain selects just it.
    func click(_ url: URL, command: Bool, shift: Bool) {
        if shift, selection != nil { extendSelection(to: url); return }
        guard command else { selection = url; return }
        extendingSelection = true
        defer { extendingSelection = false }
        if selectedURLs.contains(url) {
            selectedURLs.remove(url)
            if selection == url { selection = selectedURLs.first }
        } else {
            selectedURLs.insert(url)
            selection = url
        }
        rangeCursor = nil
    }
    /// Dragging any item of a multi-item selection moves the whole selection, not just the one under the pointer.
    func dragSet(for urls: [URL]) -> [URL] {
        guard urls.count == 1, selectedURLs.count > 1, selectedURLs.contains(urls[0]) else { return urls }
        let chosen = displayed.map(\.url).filter { selectedURLs.contains($0) }
        // An item inside a selected folder travels with the folder.
        return chosen.filter { url in !chosen.contains { $0 != url && FolderMove.isInside(url, of: $0) } }
    }
    func extendSelection(to url: URL) {
        guard let end = displayed.firstIndex(where: { $0.url == url }) else { return }
        extendingSelection = true
        defer { extendingSelection = false }
        if selection == nil { selection = url }
        guard let start = displayed.firstIndex(where: { $0.url == selection }) else { return }
        selectedURLs = Set(displayed[min(start, end)...max(start, end)].map(\.url))
        rangeCursor = url
    }
    /// ⇧-arrow: grow or shrink the range from its anchor one row at a time.
    func extendSelection(by offset: Int) {
        guard !displayed.isEmpty else { return }
        let from = (rangeCursor ?? selection).flatMap { url in displayed.firstIndex { $0.url == url } } ?? (offset > 0 ? -1 : displayed.count)
        extendSelection(to: displayed[min(max(0, from + offset), displayed.count - 1)].url)
    }
    func selectAllDisplayed() {
        extendingSelection = true
        defer { extendingSelection = false }
        selectedURLs = Set(displayed.map(\.url))
        if selection == nil { selection = displayed.first?.url }
    }
    /// What "Move to Trash" should act on: the whole selection if the item is part of it, otherwise just the item.
    func trashTargets(for entry: BrowserEntry) -> [BrowserEntry] {
        selectedURLs.contains(entry.url) && selectedURLs.count > 1 ? selectedEntries : [entry]
    }

    // MARK: Trash (with a short-lived undo)
    func trash(_ entry: BrowserEntry, protecting inUse: [URL]) throws { try trash([entry], protecting: inUse) }

    /// Moves everything to the Trash at once. Items already inside another selected folder ride along with it.
    func trash(_ entries: [BrowserEntry], protecting inUse: [URL]) throws {
        let top = entries.filter { entry in !entries.contains { $0.url != entry.url && FolderMove.isInside(entry.url, of: $0.url) } }
        if let blocked = trashBlocker(top, protecting: inUse) { throw FolderTrashError.inUse(blocked.displayName) }
        var done: [TrashedItem] = []
        var failure: Error?
        for entry in top {
            do {
                var resulting: NSURL?
                try FileManager.default.trashItem(at: entry.url, resultingItemURL: &resulting)
                done.append(TrashedItem(name: entry.displayName, original: entry.url, trashed: (resulting as URL?) ?? entry.url))
            } catch { failure = error; break }
        }
        if !done.isEmpty {
            lastTrashed = TrashBatch(items: done)
            let gone = done.map(\.original)
            expanded = expanded.filter { open in !gone.contains { FolderMove.isInside(open, of: $0) } }
            selectedURLs = selectedURLs.filter { url in !gone.contains { FolderMove.isInside(url, of: $0) } }
            if let selection, gone.contains(where: { FolderMove.isInside(selection, of: $0) }) { self.selection = nil }
            reload()
            trashNoticeTask?.cancel()
            trashNoticeTask = Task {
                try? await Task.sleep(for: .seconds(12))
                if !Task.isCancelled { lastTrashed = nil }
            }
        }
        if let failure { throw failure }
    }

    /// The first of `entries` that is, or holds, a file in `inUse`. An open file must not go to the Trash: its document
    /// would follow it there and keep saving into the Trash.
    func trashBlocker(_ entries: [BrowserEntry], protecting inUse: [URL]) -> BrowserEntry? {
        entries.first { entry in inUse.contains { FolderMove.isInside($0, of: entry.url) } }
    }

    /// Restores everything from the last batch. Anything whose place has been taken stays in the Trash and is reported.
    func undoTrash() throws {
        guard let batch = lastTrashed else { return }
        var remaining: [TrashedItem] = []
        for item in batch.items {
            if FileManager.default.fileExists(atPath: item.original.path) { remaining.append(item); continue }
            do { try FolderMove.coordinatedMove(from: item.trashed, to: item.original) } catch { remaining.append(item) }
        }
        lastTrashed = remaining.isEmpty ? nil : TrashBatch(items: remaining)
        reload()
        if let first = remaining.first { throw FolderTrashError.occupied(remaining.count == 1 ? first.name : "\(remaining.count) items") }
    }
    func dismissTrashNotice() { lastTrashed = nil }

    // MARK: Chapters (reordering from the Files tab uses the same saved order as the Manuscript tab)
    func isChapter(_ url: URL) -> Bool {
        guard chapterPath(of: url) != nil else { return false }
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && !isDirectory.boolValue
    }
    /// Where something is inside the Manuscript folder ("Act One/Chapter 2.md"), or nil when it isn't in there.
    func chapterPath(of url: URL) -> String? { manuscriptURL.flatMap { FolderMarks.key(for: url, in: $0) } }
    /// What is in the Manuscript folder, or in `folder` inside it, in the order the writer arranged it.
    func chapterNames(in folder: URL? = nil) -> [String] {
        guard let folder = folder ?? manuscriptURL else { return [] }
        let prefix = chapterPath(of: folder).map { $0 + "/" } ?? ""
        let paths = ((try? FolderListing.entries(at: folder)) ?? []).map { prefix + $0.name }
        return ManuscriptStats.arranged(paths, order: project?.chapterOrder).map { String($0.dropFirst(prefix.count)) }
    }
    func reorderChapter(_ url: URL, onto target: URL) throws {
        guard let index = chapterNames(in: target.deletingLastPathComponent()).firstIndex(of: target.lastPathComponent) else { return }
        try moveChapter(url, to: index)
    }
    /// Moves a chapter among the files and folders beside it. The whole manuscript's order is saved, so chapters inside
    /// folders keep theirs.
    func moveChapter(_ url: URL, to index: Int) throws {
        guard let manuscriptURL, chapterPath(of: url) != nil else { return }
        let folder = url.deletingLastPathComponent(), prefix = chapterPath(of: folder).map { $0 + "/" } ?? ""
        let beside = chapterNames(in: folder)
        guard !beside.isEmpty else { return }
        let order = ManuscriptStats.moved(beside, url.lastPathComponent, to: beside[min(max(0, index), beside.count - 1)])
        guard order != beside else { return }
        // Everything already arranged, with this folder's part written out again in its new order.
        let everything = ManuscriptStats.paths(in: manuscriptURL, order: project?.chapterOrder)
        let known = everything.filter { !$0.hasPrefix(prefix) }
        let start = everything.firstIndex { $0.hasPrefix(prefix) } ?? known.count
        let block = order.flatMap { name -> [String] in
            let inside = everything.filter { $0.hasPrefix(prefix + name + "/") }
            return inside.isEmpty ? [prefix + name] : inside
        }
        try setChapterOrder(Array(known.prefix(start)) + block + Array(known.dropFirst(start)))
        reload()
    }

    /// Moves a chapter's file into a folder inside Manuscript (empty for the top), at `index` among what is there or last.
    func placeChapter(_ url: URL, in folder: String, at index: Int? = nil) throws {
        guard let manuscriptURL, let path = chapterPath(of: url) else { return }
        let order = ManuscriptStats.placing(path, in: folder, at: index, in: ManuscriptStats.paths(in: manuscriptURL, order: project?.chapterOrder))
        try move([url], into: folder.isEmpty ? manuscriptURL : manuscriptURL.appendingPathComponent(folder, isDirectory: true))
        try setChapterOrder(order)
    }

    /// Creates a file or folder and refreshes whichever list is showing it.
    /// Re-reads the current folder and any open subfolders in place, without blanking the list.
    func reload() {
        refreshCategories()
        guard let current else { return }
        requestID = UUID()
        let request = requestID
        Task {
            let result = await Task.detached(priority: .userInitiated) { Result { try FolderListing.entries(at: current) } }.value
            guard request == requestID else { return }
            switch result {
            case let .success(items):
                entries = items
                refreshManuscript()
                for folder in expanded { loadChildren(folder) }
                loadCategoryContents()
            case let .failure(failure): error = failure.localizedDescription
            }
        }
    }

    func move(_ urls: [URL], into folder: URL) throws {
        guard let root else { throw FolderMoveError.outsideRoot }
        let moved = try FolderMove.perform(urls, into: folder, root: root)
        guard !moved.isEmpty else { return }
        movesMade += 1
        marks = marks.remapped(moves: moved, root: root)
        FolderMarksStore.save(marks, for: root)
        if !legacyCategories.isEmpty {
            legacyCategories = legacyCategories.remapped(moves: moved, root: root)
            FolderCategoriesStore.save(legacyCategories, for: root)
        }
        expanded = Set(expanded.map { FolderMove.rewrite($0, moves: moved) })
        expanded.insert(folder)
        if folder.standardizedFileURL != current?.standardizedFileURL { loadChildren(folder) }
        reload()
    }

    @discardableResult
    func create(_ kind: NewItemKind, named name: String, in folder: URL) throws -> URL {
        let url = try FolderCreation.create(kind, named: name, in: folder)
        if folder.standardizedFileURL != current?.standardizedFileURL { expanded.insert(folder); loadChildren(folder) }
        else { unfoldSections(kind == .folder ? ["folders", "other"] : ["files", "other"]) }
        reload()
        return url
    }
    /// Makes an untitled folder inside `folder`, opens `folder` so the new one shows, and puts its name in edit
    /// mode. Renaming goes through the usual rename checks, so a name that's already taken is politely refused.
    @discardableResult
    func createFolderToName(in folder: URL) throws -> URL {
        let url = try create(.folder, named: FolderCreation.untitledFolderName(in: folder), in: folder)
        selection = url
        renaming = url
        return url
    }
    func toggle(_ url: URL) {
        if expanded.contains(url) { expanded.remove(url) }
        else { expanded.insert(url); loadChildren(url) }
    }
    /// Category folders are always open: their contents sit at the top of the list, under the category's heading.
    private func loadCategoryContents() {
        for category in categories where !expanded.contains(category.url) { loadChildren(category.url) }
    }
    private func loadChildren(_ url: URL) {
        let request = requestID
        loadingFolders.insert(url)
        folderErrors[url] = nil
        Task {
            let result = await Task.detached(priority: .userInitiated) { Result { try FolderListing.entries(at: url) } }.value
            guard request == requestID else { return }
            loadingFolders.remove(url)
            switch result { case let .success(items): children[url] = items; case let .failure(error): folderErrors[url] = error.localizedDescription }
        }
    }
    private var scoped = false
    private var requestID = UUID()

    init() {
        if let bookmark = UserDefaults.standard.data(forKey: "writingFolder") {
            var stale = false
            do {
                let url = try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
                scoped = url.startAccessingSecurityScopedResource()
                writingFolder = url
                root = url
                current = url
                marks = FolderMarksStore.load(for: url)
                legacyCategories = FolderCategoriesStore.load(for: url)
                refreshCategories()
                if stale, let fresh = try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) {
                    UserDefaults.standard.set(fresh, forKey: "writingFolder")
                }
            } catch { self.error = "Choose the folder again: \(error.localizedDescription)" }
        }
    }
    func choose(_ url: URL) throws {
        let newScope = url.startAccessingSecurityScopedResource()
        do {
            let bookmark = try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
            if scoped { writingFolder?.stopAccessingSecurityScopedResource() }
            scoped = newScope
            visiting = nil
            writingFolder = url
            root = url
            current = url
            marks = FolderMarksStore.load(for: url)
            legacyCategories = FolderCategoriesStore.load(for: url)
            filter = nil
            expanded = []; children = [:]
            UserDefaults.standard.set(bookmark, forKey: "writingFolder")
            setDeclined(false)
            refresh()
        } catch {
            if newScope { url.stopAccessingSecurityScopedResource() }
            throw error
        }
    }
    static let declinedKey = "writingFolderDeclined"

    private func setDeclined(_ value: Bool) {
        declinedWritingFolder = value
        UserDefaults.standard.set(value, forKey: FolderBrowser.declinedKey)
    }

    /// The writer chose to work without a writing folder. Setup won't ask again, and no file is touched;
    /// choosing a folder later (Settings, or the desk's menu) turns the writing folder back on.
    func forgetWritingFolder() {
        if scoped { writingFolder?.stopAccessingSecurityScopedResource(); scoped = false }
        UserDefaults.standard.removeObject(forKey: "writingFolder")
        writingFolder = nil
        setDeclined(true)
        if visiting == nil { show(nil) }
    }

    /// Setup's "Just Open a File": no writing folder, and no more asking.
    func declineWritingFolder() { setDeclined(true) }

    /// Shows a folder in the desk for this session only, leaving the saved writing folder alone.
    func visit(_ folder: URL) {
        guard visiting?.standardizedFileURL != folder.standardizedFileURL else { return }
        visiting = folder
        show(folder)
    }

    /// Shows where a file lives for this session: the whole Fiction Project when it belongs to one, or else its folder.
    func visitHome(of file: URL) {
        let folder = file.deletingLastPathComponent()
        visit(FictionProject.enclosingProject(of: folder) ?? folder)
    }

    /// Goes back to the writing folder (or to an empty desk when there is none).
    func endVisit() {
        guard visiting != nil else { return }
        visiting = nil
        show(writingFolder)
    }

    private func show(_ folder: URL?) {
        root = folder
        current = folder
        marks = folder.map { FolderMarksStore.load(for: $0) } ?? FolderMarks()
        legacyCategories = folder.map { FolderCategoriesStore.load(for: $0) } ?? FolderCategories()
        filter = nil
        expanded = []; children = [:]
        if folder == nil { entries = []; loading = false; error = nil; refreshCategories() } else { refresh() }
    }

    /// Whether the desk is showing `file`'s place: inside what it shows, the folder the file is in or above it.
    func isShown(_ file: URL) -> Bool {
        guard let root else { return false }
        return FolderMove.isInside(file, of: root)
    }

    /// True when the desk is on the writing folder and `file` isn't in it.
    func isOutsideWritingFolder(_ file: URL) -> Bool {
        guard let writingFolder else { return false }
        return !FolderMove.isInside(file, of: writingFolder)
    }

    /// Whether `file` is inside the Fiction Project the desk is in. The desk can stay in a project while a file from
    /// elsewhere is open, and project tools (name highlights, scene tags) are about that project's own files.
    func isInProject(_ file: URL?) -> Bool {
        guard let file, let projectURL else { return false }
        return FolderMove.isInside(file, of: projectURL)
    }

    /// Keeps the desk in step with the open file. A file in the writing folder ends a visit and enters its project;
    /// with no writing folder, the desk simply shows the file's own project or folder. A file elsewhere, with a writing folder
    /// set, changes nothing: the desk offers to show its folder instead of moving on its own.
    func follow(_ file: URL) {
        if let writingFolder {
            if visiting != nil, FolderMove.isInside(file, of: writingFolder) { endVisit() }
        } else if !isShown(file) {
            visitHome(of: file)
        }
        enterProject(containing: file)
    }

    func navigate(_ url: URL, leavingProject: Bool = false) {
        guard let root, FolderMove.isInside(url, of: root) else { return }
        // Inside a project the desk shows only that project; leaving is always an explicit choice.
        if let projectURL, !leavingProject, !FolderMove.isInside(url, of: projectURL) { return }
        current = url
        expanded = []; children = [:]
        refresh()
    }
    func up() {
        guard let current, current.standardizedFileURL != viewRoot?.standardizedFileURL else { return }
        navigate(current.deletingLastPathComponent())
    }

    // MARK: Categories (real folders at the top of the writing folder; see `CategoryFolder`)
    /// True while the listing is the writing folder itself, where categories can be created.
    var canManageCategories: Bool {
        guard projectURL == nil, visiting == nil, let root, let current else { return false }
        return current.standardizedFileURL.path == root.standardizedFileURL.path
    }
    /// Re-reads which folders at the top of the writing folder are categories. It reads only that one listing and
    /// the small marker files, so it runs straight away: everything that files or creates by category sees the result.
    private func refreshCategories() {
        guard canManageCategories, let root else {
            if !categories.isEmpty { categories = [] }
            return
        }
        let found = ((try? FolderListing.entries(at: root)) ?? []).compactMap { entry in
            entry.category.map { DeskCategory(url: entry.url, marker: $0) }
        }.sorted { a, b in
            switch (a.marker.order, b.marker.order) {
            case let (x?, y?) where x != y: return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
        }
        if found != categories { categories = found }
    }
    func category(withID id: String) -> DeskCategory? { categories.first { $0.id == id } }
    /// The category an item is filed under: the category folder it sits directly inside.
    func categoryID(of entry: BrowserEntry) -> String? {
        let parent = entry.url.deletingLastPathComponent().standardizedFileURL.path
        return categories.first { $0.url.standardizedFileURL.path == parent }?.id
    }
    private static func foldKey(_ id: String) -> String { "category:\(id)" }
    func isCategoryFolded(_ id: String) -> Bool { isSectionFolded(FolderBrowser.foldKey(id)) }
    func toggleCategory(_ id: String) { toggleSection(FolderBrowser.foldKey(id)) }

    /// Makes the category's folder, last in the order.
    @discardableResult
    func addCategory(named name: String) throws -> URL {
        guard canManageCategories, let root else { throw FolderCreationError.noCategory }
        let last = categories.compactMap(\.marker.order).max() ?? (categories.count - 1)
        let url = try CategoryFolder.create(named: name, in: root, order: last + 1)
        reload()
        return url
    }
    /// Renames the folder itself, so anything open inside follows it, as with any rename on the desk.
    @discardableResult
    func renameCategory(_ id: String, to name: String) throws -> URL {
        guard let category = category(withID: id) else { throw FolderCreationError.noCategory }
        let folded = isCategoryFolded(id)
        let url = try rename(BrowserEntry(url: category.url, isDirectory: true), to: name)
        if folded {
            foldedSections.remove(FolderBrowser.foldKey(id))
            foldedSections.insert(FolderBrowser.foldKey(url.lastPathComponent))
            UserDefaults.standard.set(foldedSections.sorted(), forKey: FolderBrowser.foldedSectionsKey)
        }
        return url
    }
    /// Stops a folder being a category. Nothing moves: it stays an ordinary folder with everything still inside.
    func removeCategory(_ id: String) throws {
        guard let category = category(withID: id) else { return }
        try CategoryFolder.unmark(category.url)
        reload()
    }
    func moveCategory(_ id: String, by offset: Int) throws {
        var list = categories
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        let target = min(max(0, index + offset), list.count - 1)
        guard target != index else { return }
        list.insert(list.remove(at: index), at: target)
        for (order, category) in list.enumerated() where category.marker.order != order {
            var marker = category.marker
            marker.order = order
            try CategoryFolder.write(marker, in: category.url)
        }
        reload()
    }
    func setCategoryColor(_ id: String, _ color: MarkColor?) throws {
        guard var marker = category(withID: id)?.marker, let url = category(withID: id)?.url else { return }
        marker.color = color
        try CategoryFolder.write(marker, in: url)
        reload()
    }
    /// Files items under a category by moving them into its folder, or back to the top of the writing folder with nil.
    func assign(_ urls: [URL], to id: String?) throws {
        guard let root else { return }
        let destination: URL
        if let id {
            guard let category = category(withID: id) else { throw FolderCreationError.noCategory }
            destination = category.url
            unfoldSections([FolderBrowser.foldKey(id)])
        } else {
            destination = root
        }
        try move(urls, into: destination)
    }
    func assign(_ url: URL, to id: String?) throws { try assign([url], to: id) }
    /// Makes a file or folder inside the category's folder, opening the category if it was folded so the new item shows.
    @discardableResult
    func create(_ kind: NewItemKind, named name: String, inCategory id: String) throws -> URL {
        guard let category = category(withID: id) else { throw FolderCreationError.noCategory }
        unfoldSections([FolderBrowser.foldKey(id)])
        return try create(kind, named: name, in: category.url)
    }
    /// An untitled folder in the category, waiting for its name, as `createFolderToName(in:)` does.
    @discardableResult
    func createFolderToName(inCategory id: String) throws -> URL {
        guard let category = category(withID: id) else { throw FolderCreationError.noCategory }
        unfoldSections([FolderBrowser.foldKey(id)])
        return try createFolderToName(in: category.url)
    }

    // MARK: Categories from before 1.0
    /// Categories kept only in Sable's settings, as before 1.0, that still have to become folders. Empty once converted.
    var hasLegacyCategories: Bool { canManageCategories && !legacyCategories.isEmpty }
    /// Takes the safety snapshot before the conversion moves anything. The app sets it to save a Revisions snapshot;
    /// without it, nothing is converted.
    static var safetySnapshot: (@Sendable (_ root: URL, _ files: [URL]) throws -> Void)?

    /// What converting would do: each old category, the folder it becomes, and the items that move into it.
    func legacyConversionPlan() -> [(category: FolderCategory, folderName: String, items: [URL])] {
        guard let root, hasLegacyCategories else { return [] }
        var reserved: Set<String> = []
        var plan: [(category: FolderCategory, folderName: String, items: [URL])] = []
        for category in legacyCategories.list {
            var name = CategoryFolder.freeName(for: category.name, in: root) ?? "Category"
            // Two old categories that clean up to the same name each get their own folder.
            if reserved.contains(name.lowercased()) { name = CategoryFolder.freeName(for: name + " 2", in: root) ?? name }
            reserved.insert(name.lowercased())
            // Only items still at the top of the writing folder move; anything already moved elsewhere stays put.
            let items = legacyCategories.members(of: category.id).compactMap { key -> URL? in
                guard !key.contains("/") else { return nil }
                let url = root.appendingPathComponent(key)
                return FileManager.default.fileExists(atPath: url.path) && !FictionProject.isProject(url) && !CategoryFolder.isCategory(url) ? url : nil
            }
            plan.append((category, name, items))
        }
        return plan
    }

    /// Turns the old categories into folders: a safety snapshot of every Markdown file that will move, then one
    /// folder per category (keeping its color, order, and fold), then the moves. A category is forgotten only once its
    /// items are in its folder, so a failure part way leaves the rest to try again.
    func convertLegacyCategories() async throws {
        guard let root else { throw FolderCreationError.noCategory }
        guard let snapshot = FolderBrowser.safetySnapshot else { throw FolderCreationError.noSnapshot }
        let plan = legacyConversionPlan()
        guard !plan.isEmpty else { return }
        let files = plan.flatMap(\.items).flatMap { FolderBrowser.markdownFiles(at: $0) }
        if !files.isEmpty { try await Task.detached { try snapshot(root, files) }.value }
        let firstOrder = (categories.compactMap(\.marker.order).max() ?? -1) + 1
        for (index, step) in plan.enumerated() {
            let folder = root.appendingPathComponent(step.folderName, isDirectory: true)
            if !FileManager.default.fileExists(atPath: folder.path) {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            }
            try CategoryFolder.write(CategoryMarker(color: step.category.color, order: firstOrder + index), in: folder)
            if step.category.collapsed { foldedSections.insert(FolderBrowser.foldKey(step.folderName)) }
            if !step.items.isEmpty { try move(step.items, into: folder) }
            legacyCategories.delete(step.category.id)
            FolderCategoriesStore.save(legacyCategories, for: root)
        }
        UserDefaults.standard.set(foldedSections.sorted(), forKey: FolderBrowser.foldedSectionsKey)
        reload()
    }
    /// Forgets the old categories without moving anything.
    func forgetLegacyCategories() {
        guard let root else { return }
        legacyCategories = FolderCategories()
        FolderCategoriesStore.save(legacyCategories, for: root)
    }
    /// The Markdown and text files at `url`, or beneath it when it's a folder.
    nonisolated static func markdownFiles(at url: URL) -> [URL] {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return [] }
        guard isDirectory.boolValue else { return MarkdownFileTypes.isMarkdownOrText(url) ? [url] : [] }
        guard let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        return walker.compactMap { $0 as? URL }.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true && MarkdownFileTypes.isMarkdownOrText($0) }
    }

    // MARK: Folding the desk's headings
    func isSectionFolded(_ id: String) -> Bool { foldedSections.contains(id) }
    func toggleSection(_ id: String) {
        if foldedSections.contains(id) { foldedSections.remove(id) } else { foldedSections.insert(id) }
        UserDefaults.standard.set(foldedSections.sorted(), forKey: FolderBrowser.foldedSectionsKey)
    }
    /// Something new was made in a folded heading: open it, so the new item isn't hidden from the writer who made it.
    private func unfoldSections(_ ids: [String]) {
        guard ids.contains(where: { foldedSections.contains($0) }) else { return }
        foldedSections.subtract(ids)
        UserDefaults.standard.set(foldedSections.sorted(), forKey: FolderBrowser.foldedSectionsKey)
    }

    // MARK: Fiction Projects
    var canLeaveProject: Bool {
        guard let projectURL, let root else { return false }
        return projectURL.standardizedFileURL != root.standardizedFileURL
    }
    func leaveProject() {
        guard canLeaveProject, let projectURL else { return }
        navigate(projectURL.deletingLastPathComponent(), leavingProject: true)
    }
    /// Follows the open document: opening a file that belongs to a project brings the desk into that project.
    func enterProject(containing file: URL) {
        guard let root, let found = FictionProject.projectRoot(containing: file, within: root),
              found.standardizedFileURL != projectURL?.standardizedFileURL else { return }
        navigate(found, leavingProject: true)
    }
    @discardableResult
    func createProject(named name: String, starterFiles: Bool) throws -> URL {
        guard let current, projectURL == nil else { throw FictionProjectError.alreadyProject }
        let url = try FictionProject.create(named: name, in: current, starterFiles: starterFiles)
        navigate(url)
        return url
    }
    func adoptAsProject(_ url: URL, addStandardFolders: Bool) throws {
        try FictionProject.adopt(url, addStandardFolders: addStandardFolders)
        updateProject()
        reload()
    }
    func convertToRegularFolder(_ url: URL) throws {
        try FictionProject.convertToRegularFolder(url)
        updateProject()
        reload()
    }
    /// What the "+" on a project folder adds: chapters for Manuscript, and characters, locations, or world notes
    /// for their folders (including folders inside them, like Characters/Villains).
    func projectItem(forFolder url: URL) -> NewProjectItem? {
        guard let projectURL, FolderMove.isInside(url, of: projectURL), url.standardizedFileURL.path != projectURL.standardizedFileURL.path else { return nil }
        if isManuscript(url) || chapterPath(of: url) != nil { return .chapter }
        switch CardParsing.kindByLocation(url.appendingPathComponent("x.md"), projectRoot: projectURL) {
        case .character?: return .character
        case .location?: return .location
        case .lore?: return .lore
        case nil: return nil
        }
    }

    @discardableResult
    func createProjectItem(_ item: NewProjectItem, named name: String, in folder: URL? = nil) throws -> URL {
        guard let projectURL else { throw FictionProjectError.notProject }
        let url = try FictionProject.createItem(item, named: name, in: projectURL, folder: folder)
        let folder = url.deletingLastPathComponent()
        if folder.standardizedFileURL != current?.standardizedFileURL { expanded.insert(folder); loadChildren(folder) }
        reload()
        return url
    }
    /// The card type a file would show as, judging by where it lives in the project.
    func cardKind(of entry: BrowserEntry) -> CardKind? {
        guard let projectURL, !entry.isDirectory else { return nil }
        return CardParsing.isCandidate(entry.url, projectRoot: projectURL) ? CardParsing.kindByLocation(entry.url, projectRoot: projectURL) : nil
    }
    func refresh() {
        refreshCategories()
        guard let current else { return }
        requestID = UUID()
        let request = requestID
        loading = true
        error = nil
        entries = []
        children = [:]; loadingFolders = []; folderErrors = [:]
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try FolderListing.entries(at: current) }
            }.value
            guard request == requestID else { return }
            loading = false
            switch result {
            case let .success(items):
                entries = items
                refreshManuscript()
                for folder in expanded { loadChildren(folder) }
                loadCategoryContents()
            case let .failure(failure): error = failure.localizedDescription
            }
        }
    }
}

private enum SectionKind {
    case projects, folders, files, other
    case category(DeskCategory)
}
private struct SectionHeader: Identifiable {
    let kind: SectionKind
    let title: String
    let count: Int
    var id: String {
        switch kind {
        case .projects: return "projects"
        case .folders: return "folders"
        case .files: return "files"
        case .other: return "other"
        case let .category(category): return "category:\(category.id)"
        }
    }
}
private enum TreeItem: Identifiable {
    case header(SectionHeader)
    case row(BrowserRow)
    var id: String {
        switch self {
        case let .header(header): return "header:" + header.id
        case let .row(row): return "row:" + row.entry.url.absoluteString
        }
    }
    var row: BrowserRow? { if case let .row(row) = self { return row } else { return nil } }
}

struct FolderBrowserSection: View {
    @EnvironmentObject private var browser: FolderBrowser
    let currentURL: URL?
    let search: String
    let chooseFolder: () -> Void
    let switchFile: (URL) -> Void
    let showParallel: (URL) -> Void
    var parallelURL: URL? = nil
    var showCard: (URL) -> Void = { _ in }
    /// Called before the open document's file is trashed, so the editor can let go of it first.
    var releaseCurrentDocument: () -> Void = {}
    @State private var pendingTrash: [BrowserEntry] = []
    @State private var showNewItem = false
    @State private var newKind = NewItemKind.file
    @State private var newProjectItem: NewProjectItem?
    @State private var showNewProject = false
    @State private var projectName = ""
    @State private var projectStarter = true
    @State private var convertTarget: URL?
    @State private var showCategoryAlert = false
    @State private var categoryEditing: DeskCategory?
    @State private var categoryName = ""
    @State private var targetedHeader: String?
    @State private var hoveredHeader: String?
    /// The category a new file named in the alert goes into, when it was made from a category's heading.
    @State private var newCategory: DeskCategory?
    @State private var confirmLegacyConversion = false
    @State private var converting = false
    @State private var legacyNoticeDismissed = false
    @State private var adoptTarget: URL?
    @State private var newFolder: URL?
    @State private var newName = ""
    @State private var problem: String?
    @FocusState private var listFocused: Bool

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var searching: Bool { !query.isEmpty }
    /// Search and color filters show a flat list with folder paths; otherwise the expandable tree.
    private var flat: Bool { searching || browser.filter != nil }

    private var rows: [BrowserRow] {
        if searching { return browser.searchResults.map { BrowserRow(entry: $0, depth: 0) } }
        if let filter = browser.filter { return browser.markedEntries(matching: filter).map { BrowserRow(entry: $0, depth: 0) } }
        return browser.visibleEntries
    }

    var body: some View { projectDialogs(creationDialogs(content)) }

    private var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let current = browser.current {
                fileElsewhereNote
                if let project = browser.project, let projectURL = browser.projectURL { projectHeader(project, projectURL) }
                breadcrumbBar(current)
                if !browser.marks.isEmpty { filterBar }
                if browser.hasLegacyCategories && !legacyNoticeDismissed { legacyCategoryNotice }
                let items = flat ? rows.map { TreeItem.row($0) } : treeItems()
                let shown = items.compactMap(\.row)
                let _ = browser.recordDisplayed(shown.map(\.entry))
                ScrollViewReader { proxy in
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        switch item {
                        case let .header(header): headerView(header, first: index == 0)
                        case let .row(row):
                            BrowserRowView(entry: row.entry, depth: row.depth, currentURL: currentURL, showPath: flat,
                                           parallelURL: parallelURL, switchFile: switchFile, showParallel: showParallel,
                                           promptNew: { promptNew($0, in: $1) }, dropOnRow: dropOnRow, rename: rename, trash: requestTrash,
                                           showCard: showCard, convertProject: { convertTarget = $0 }, adoptFolder: { adoptTarget = $0 },
                                           newCategory: { promptCategory(nil) }, addToFolder: addToFolder,
                                           fileUnder: { url, id in attempt { try browser.assign(url, to: id) } })
                                .id(row.entry.url)
                        }
                    }
                }
                .focusable().focused($listFocused).focusEffectDisabled()
                .accessibilityElement(children: .contain)
                .accessibilityLabel(flat ? "Search results" : "Files and folders")
                .onKeyPress(phases: .down) { handleKey($0, rows: shown) }
                .onChange(of: browser.selection) { _, new in if new != nil { listFocused = true } }
                // A new folder's name field can be below the fold; bring it into view once its row exists.
                .onChange(of: shown.count) { _, _ in
                    if let url = browser.renaming, shown.contains(where: { $0.entry.url == url }) { proxy.scrollTo(url) }
                }
                }
                emptyState(shownCount: shown.count)
                if let item = browser.lastTrashed { trashNotice(item) }
                if !browser.folderErrors.isEmpty { Text("A subfolder could not be read. Refresh or choose the folder again.").font(.caption).foregroundStyle(.secondary) }
            } else {
                // No writing folder and no saved file yet: one quiet line, nothing to click.
                Text("Save this file and its folder appears here. A writing folder, if you want one, is in Settings.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let error = browser.error { Text(error).font(.caption).foregroundStyle(.secondary) }
        }
        .onAppear { if browser.entries.isEmpty { browser.refresh() } }
        .onChange(of: search) { _, value in browser.updateSearch(value) }
        .onChange(of: browser.current) { _, _ in browser.updateSearch(search) }
    }

    /// When the open file isn't in the writing folder, one quiet line says so and offers its folder for this session.
    /// The desk never moves by itself, and the saved writing folder never changes.
    @ViewBuilder
    private var fileElsewhereNote: some View {
        if let visiting = browser.visiting {
            HStack(spacing: 6) {
                Image(systemName: "folder").accessibilityHidden(true)
                Text("Showing “\(visiting.lastPathComponent)” for now").lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                if let writing = browser.writingFolder {
                    Button("Back to \(writing.lastPathComponent)") { browser.endVisit() }
                        .buttonStyle(.plain).foregroundStyle(Color.accentColor).lineLimit(1)
                        .help("Show your writing folder again")
                        .accessibilityLabel("Back to the writing folder, \(writing.lastPathComponent)")
                }
            }
            .font(.caption).foregroundStyle(.secondary)
            .accessibilityElement(children: .contain)
        } else if let file = currentURL, browser.isOutsideWritingFolder(file) {
            HStack(spacing: 6) {
                Text("“\(file.deletingPathExtension().lastPathComponent)” is in \(file.deletingLastPathComponent().lastPathComponent), outside your writing folder.")
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Show Folder") { browser.visitHome(of: file) }
                    .buttonStyle(.plain).foregroundStyle(Color.accentColor)
                    .help("Show this file's folder, or its whole project, here until you go back. Your writing folder stays as it is.")
                    .accessibilityLabel("Show the folder of the open file")
            }
            .font(.caption).foregroundStyle(.secondary)
            .accessibilityElement(children: .contain)
        }
    }

    private func creationDialogs<V: View>(_ view: V) -> some View {
        view
        .alert(newProjectItem?.title ?? newKind.title, isPresented: $showNewItem) {
            TextField(newProjectItem?.prompt ?? (newKind == .file ? "Untitled.md" : "Folder name"), text: $newName)
            Button("Create") { createItem() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("In “\(newFolder?.lastPathComponent ?? "")”") }
        .alert(categoryEditing == nil ? "New Category" : "Rename Category", isPresented: $showCategoryAlert) {
            TextField("School, Work, Hobbies…", text: $categoryName)
            Button(categoryEditing == nil ? "Create" : "Rename") { saveCategory() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("A category is a folder at the top of your writing folder. Drag files and folders onto its heading to move them inside.") }
        .sheet(isPresented: $showNewProject) {
            NewProjectSheet(name: $projectName, starter: $projectStarter, location: browser.current?.lastPathComponent ?? "your writing folder",
                            create: createProject, cancel: { showNewProject = false })
        }
    }

    private func projectDialogs<V: View>(_ view: V) -> some View {
        view
        .confirmationDialog("Convert to a regular folder?", isPresented: Binding(get: { convertTarget != nil }, set: { if !$0 { convertTarget = nil } }), titleVisibility: .visible) {
            Button("Convert to Regular Folder") { convertProject() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Every file and folder stays exactly as it is, and other editors keep working. Sable just stops treating it as a Fiction Project, so the project-only view and character cards go away.") }
        .confirmationDialog("Make this a Fiction Project?", isPresented: Binding(get: { adoptTarget != nil }, set: { if !$0 { adoptTarget = nil } }), titleVisibility: .visible) {
            Button("Add Standard Folders") { adopt(addFolders: true) }
            Button("Keep My Folders As They Are") { adopt(addFolders: false) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Nothing is moved or changed. Standard folders (Manuscript, Characters, Locations, World, Notes, Images) are only added if you choose to, and existing ones are reused. You can convert it back at any time.") }
        .confirmationDialog(trashTitle, isPresented: Binding(get: { !pendingTrash.isEmpty }, set: { if !$0 { pendingTrash = [] } }), titleVisibility: .visible) {
            Button("Move to Trash", role: .destructive) { performTrash(pendingTrash) }
            Button("Cancel", role: .cancel) { pendingTrash = [] }
        } message: { Text(trashMessage) }
        .alert("That didn’t work", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
    }

    // MARK: Header pieces

    // MARK: Sections: fiction projects, your own categories, then everything else

    private enum RowGroup { case folder, file, other }
    private func group(of entry: BrowserEntry) -> RowGroup {
        guard browser.foldersFirst else { return .other }
        return entry.isDirectory ? .folder : .file
    }

    /// A top-level entry together with any rows expanded beneath it.
    private struct Block { var rows: [BrowserRow]; var entry: BrowserEntry { rows[0].entry } }

    /// Builds the list. Headings only appear once a folder holds a project or you have made categories,
    /// so a plain library stays as quiet as ever.
    private func treeItems() -> [TreeItem] {
        let all = browser.visibleEntries
        var blocks: [Block] = []
        for row in all {
            if row.depth == 0 || blocks.isEmpty { blocks.append(Block(rows: [row])) } else { blocks[blocks.count - 1].rows.append(row) }
        }
        let hasProjects = blocks.contains { $0.entry.isProject }
        let useCategories = !browser.categories.isEmpty
        guard hasProjects || useCategories else { return all.map { .row($0) } }

        var items: [TreeItem] = []
        func add(_ chosen: [Block]) { for block in chosen { items += block.rows.map { .row($0) } } }
        let projects = blocks.filter { $0.entry.isProject }
        if !projects.isEmpty {
            items.append(.header(SectionHeader(kind: .projects, title: "Fiction Projects", count: projects.count)))
            if !browser.isSectionFolded("projects") { add(projects) }
        }
        if useCategories {
            for category in browser.categories {
                let members = blocks.filter { !$0.entry.isProject && browser.categoryID(of: $0.entry) == category.id }
                // Empty categories stay visible in the writing folder so there's somewhere to drop folders.
                items.append(.header(SectionHeader(kind: .category(category), title: category.name, count: members.count)))
                if !browser.isCategoryFolded(category.id) { add(members) }
            }
        }
        let rest = blocks.filter { !$0.entry.isProject && (!useCategories || browser.categoryID(of: $0.entry) == nil) }
        var previous: RowGroup?
        var folded = false
        for block in rest {
            let current = group(of: block.entry)
            if current != previous {
                let count = rest.filter { group(of: $0.entry) == current }.count
                let header = switch current {
                case .folder: SectionHeader(kind: .folders, title: "Folders", count: count)
                case .file: SectionHeader(kind: .files, title: "Files", count: count)
                case .other: SectionHeader(kind: .other, title: "Folders & Files", count: count)
                }
                items.append(.header(header))
                folded = browser.isSectionFolded(header.id)
                previous = current
            }
            if !folded { items += block.rows.map { .row($0) } }
        }
        return items
    }

    @ViewBuilder
    private func headerView(_ header: SectionHeader, first: Bool) -> some View {
        switch header.kind {
        case let .category(category): categoryHeader(category, count: header.count, first: first)
        case .folders, .files, .other:
            plainHeader(header, first: first)
                // Dropping a folder or file here takes it out of its category.
                .dropDestination(for: URL.self) { urls, _ in dropOnHeader(urls, category: nil) } isTargeted: { setTargeted(header.id, $0) }
                .background(targetedHeader == header.id ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 6))
        case .projects: plainHeader(header, first: first)
        }
    }

    /// Fiction Projects, Folders, and Files fold like a category: click the heading to tuck its rows away.
    /// Folded, it shows how many it holds, so nothing seems to have gone missing.
    private func plainHeader(_ header: SectionHeader, first: Bool) -> some View {
        let folded = browser.isSectionFolded(header.id)
        return Button { withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .smooth(duration: 0.2)) { browser.toggleSection(header.id) } } label: {
            HStack(spacing: 6) {
                Image(systemName: folded ? "chevron.right" : "chevron.down").font(.system(size: 8, weight: .bold)).frame(width: 10)
                Text(header.title.uppercased()).lineLimit(1)
                if folded { Text("\(header.count)") }
                Spacer(minLength: 0)
            }
            .font(.system(size: 9.5, weight: .semibold)).tracking(1.1).foregroundStyle(.secondary)
            .padding(.horizontal, 8).padding(.top, first ? 2 : 12).padding(.bottom, 3)
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(folded ? "Show \(header.title.lowercased())" : "Fold \(header.title.lowercased()) away")
        .accessibilityLabel(header.title)
        .accessibilityValue("\(header.count) \(header.count == 1 ? "item" : "items"), \(folded ? "collapsed" : "expanded")")
        .accessibilityHint(folded ? "Expands the section" : "Collapses the section")
        .accessibilityAddTraits(.isHeader)
    }

    /// The category's fold button, with its VoiceOver actions. Kept apart from the header so each expression
    /// stays small enough for the compiler to type-check quickly.
    private func categoryToggle(_ category: DeskCategory, count: Int, folded: Bool) -> some View {
        let label: String = "Category " + category.name
        let items: String = count == 1 ? "item" : "items"
        let state: String = folded ? "collapsed" : "expanded"
        let value: String = "\(count) " + items + ", " + state
        let hint: String = folded ? "Expands the category" : "Collapses the category"
        let button = Button { foldCategory(category) } label: { categoryLabel(category, count: count, folded: folded) }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(label))
            .accessibilityValue(Text(value))
            .accessibilityHint(Text(hint))
            .accessibilityAddTraits(.isHeader)
        return categoryActions(button, category)
    }

    /// VoiceOver's actions on a category header, the same as its context menu.
    private func categoryActions(_ view: some View, _ category: DeskCategory) -> some View {
        view
        .accessibilityAction(named: "New Markdown file in category") { promptNew(.file, category: category) }
        .accessibilityAction(named: "New folder in category") { promptNew(.folder, category: category) }
        .accessibilityAction(named: "Rename") { promptCategory(category) }
        .accessibilityAction(named: "Move up") { attempt { try browser.moveCategory(category.id, by: -1) } }
        .accessibilityAction(named: "Move down") { attempt { try browser.moveCategory(category.id, by: 1) } }
    }

    private func categoryLabel(_ category: DeskCategory, count: Int, folded: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: folded ? "chevron.right" : "chevron.down").font(.system(size: 8, weight: .bold)).frame(width: 10)
            if let color = category.color { Circle().fill(color.color).frame(width: 7, height: 7) }
            Text(category.name.uppercased()).lineLimit(1)
            Text("\(count)").foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .font(.system(size: 9.5, weight: .semibold)).tracking(1.1).foregroundStyle(.secondary)
        .padding(.horizontal, 8).padding(.vertical, 5).contentShape(Rectangle())
    }

    private func foldCategory(_ category: DeskCategory) {
        withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .smooth(duration: 0.2)) { browser.toggleCategory(category.id) }
    }

    private func categoryHeader(_ category: DeskCategory, count: Int, first: Bool) -> some View {
        let id = "category:\(category.id)"
        let folded = browser.isCategoryFolded(category.id)
        return HStack(spacing: 4) {
            categoryToggle(category, count: count, folded: folded)
            // The same quiet "+" a folder shows on hover, for making something that starts out in this category.
            if hoveredHeader == id && browser.canManageCategories {
                Menu {
                    Button("New Markdown File…") { promptNew(.file, category: category) }
                    Button("New Folder") { promptNew(.folder, category: category) }
                } label: {
                    Image(systemName: "plus.circle").font(.system(size: 12)).foregroundStyle(Color.secondary).frame(width: 22, height: 20)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help("Add to \(category.name)").accessibilityLabel("Add to \(category.name)")
            }
        }
        .onHover { hovering in if hovering { hoveredHeader = id } else if hoveredHeader == id { hoveredHeader = nil } }
        .padding(.top, first ? 2 : 10)
        .background(targetedHeader == id ? Color.accentColor.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 6))
        .dropDestination(for: URL.self) { urls, _ in dropOnHeader(urls, category: category.id) } isTargeted: { setTargeted(id, $0) }
        .help("Drag folders and files here to file them under \(category.name)")
        .contextMenu { categoryMenu(category) }
    }

    @ViewBuilder private func categoryMenu(_ category: DeskCategory) -> some View {
        if browser.canManageCategories {
            Button("New Markdown File in \(category.name)…") { promptNew(.file, category: category) }
            Button("New Folder in \(category.name)") { promptNew(.folder, category: category) }
            Divider()
        }
        Button("Rename…") { promptCategory(category) }
        Menu("Color") {
            ForEach(MarkColor.allCases, id: \.self) { color in
                Button { attempt { try browser.setCategoryColor(category.id, color) } } label: {
                    Label { Text(browser.label(for: color) + (category.color == color ? " ✓" : "")) } icon: { Image(nsImage: color.swatch) }
                }
            }
            if category.color != nil { Divider(); Button("No Color") { attempt { try browser.setCategoryColor(category.id, nil) } } }
        }
        Divider()
        Button("Move Up") { attempt { try browser.moveCategory(category.id, by: -1) } }.disabled(browser.categories.first?.id == category.id)
        Button("Move Down") { attempt { try browser.moveCategory(category.id, by: 1) } }.disabled(browser.categories.last?.id == category.id)
        Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([category.url]) }
        Divider()
        Button("Turn into Regular Folder") { attempt { try browser.removeCategory(category.id) } }
            .help("\(category.name) stays a folder with everything still inside; it just stops being a category")
    }

    private func setTargeted(_ id: String, _ on: Bool) {
        if on { targetedHeader = id } else if targetedHeader == id { targetedHeader = nil }
    }

    /// Dropping on a category's heading moves items into its folder; on Folders or Files, back to the top of the
    /// writing folder. Projects and other categories stay where they are, and anything from elsewhere gets a hint.
    private func dropOnHeader(_ urls: [URL], category: String?) -> Bool {
        guard let root = browser.root else { return false }
        let movable = browser.dragSet(for: urls).filter { url in
            FolderMove.isInside(url, of: root) && url.standardizedFileURL != root.standardizedFileURL
                && FileManager.default.fileExists(atPath: url.path) && !FictionProject.isProject(url) && !CategoryFolder.isCategory(url)
        }
        guard !movable.isEmpty else {
            problem = "Drag folders and files from this list onto a category to move them into it."
            return false
        }
        attempt { try browser.assign(movable, to: category) }
        return true
    }

    /// Runs a desk action that touches the disk, showing what went wrong if it fails.
    private func attempt(_ action: () throws -> Void) {
        do { try action() } catch { problem = error.localizedDescription }
    }

    private func promptCategory(_ editing: DeskCategory?) {
        categoryEditing = editing
        categoryName = editing?.name ?? ""
        showCategoryAlert = true
    }

    private func saveCategory() {
        attempt {
            if let editing = categoryEditing { try browser.renameCategory(editing.id, to: categoryName) }
            else { try browser.addCategory(named: categoryName) }
        }
    }

    private func projectHeader(_ project: FictionProject, _ url: URL) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "books.vertical.fill").font(.system(size: 15)).foregroundStyle(Color.accentColor).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(project.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text("FICTION PROJECT").font(.system(size: 9, weight: .medium)).tracking(1.2).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Fiction Project: \(project.title)")
            Spacer(minLength: 0)
            if browser.canLeaveProject {
                Button { browser.leaveProject() } label: {
                    Label("Leave", systemImage: "rectangle.portrait.and.arrow.right").font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered).controlSize(.small)
                .help("Leave this project and see all your files").accessibilityLabel("Leave project")
            }
            Menu {
                if browser.canLeaveProject { Button("Leave Project") { browser.leaveProject() } }
                Button("Start Here Guide") { openGuide(in: url) }
                Button("Concept") { openConcept(in: url) }
                Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                Divider()
                Button("Convert to Regular Folder…") { convertTarget = url }
            } label: { Image(systemName: "ellipsis").frame(width: 22, height: 22) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Project options")
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
        .accessibilityElement(children: .contain)
    }

    /// Focusing a folder narrows the desk to it; the trail shows the way back out.
    private func breadcrumbBar(_ current: URL) -> some View {
        HStack(spacing: 6) {
            Button { browser.up() } label: { Image(systemName: "arrow.up") }.help("Show the parent folder")
                .disabled(current == browser.root).accessibilityLabel("Parent folder").accessibilityHint("Shows the folder that holds this one")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(browser.breadcrumbs.enumerated()), id: \.element) { index, url in
                        if index > 0 { Image(systemName: "chevron.right").font(.system(size: 8)).foregroundStyle(.secondary).accessibilityHidden(true) }
                        BreadcrumbChip(url: url, isCurrent: url == current, navigate: { browser.navigate(url) }, drop: move)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Folder path")
            Spacer(minLength: 0)
            if browser.loading || browser.searching { ProgressView().controlSize(.small).accessibilityLabel(browser.searching ? "Searching" : "Loading") }
            Menu {
                if browser.projectURL != nil {
                    ForEach(NewProjectItem.allCases, id: \.self) { item in Button(item.title + "…") { promptItem(item) } }
                    Divider()
                }
                Button("New Markdown File…") { promptNew(.file, in: browser.current) }
                Button("New Folder") { promptNew(.folder, in: browser.current) }
                if browser.projectURL == nil {
                    Divider()
                    Button("New Fiction Project…") { projectName = ""; showNewProject = true }
                    if browser.canManageCategories { Button("New Category…") { promptCategory(nil) } }
                }
            } label: { Image(systemName: "plus") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help("Create a Markdown file or folder in \(current.lastPathComponent)").accessibilityLabel("New file or folder")
            Menu {
                Button("Choose Writing Folder…", action: chooseFolder)
                Button("Refresh") { browser.refresh() }
                Button("Collapse All Folders") { browser.collapseAll() }.disabled(browser.expanded.isEmpty)
                if browser.projectURL == nil, let root = browser.root { Button("Back to \(root.lastPathComponent)") { browser.navigate(root) } }
                if browser.visiting != nil, let writing = browser.writingFolder { Button("Back to Writing Folder (\(writing.lastPathComponent))") { browser.endVisit() } }
                if browser.canLeaveProject { Button("Leave Project") { browser.leaveProject() } }
            } label: { Image(systemName: "ellipsis.circle") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("File browser menu")
        }.buttonStyle(.plain).padding(.vertical, 4)
    }

    private var filterBar: some View {
        HStack(spacing: 6) {
            FilterChip(active: browser.filter == nil, help: "Show all files") { browser.filter = nil } label: {
                Text("All").font(.system(size: 11))
            }
            if !browser.marks.pinned.isEmpty {
                FilterChip(active: browser.filter == .pinned, help: "Show pinned items") { browser.filter = .pinned } label: {
                    Image(systemName: "pin.fill").font(.system(size: 10))
                }
            }
            ForEach(browser.marks.usedColors, id: \.self) { color in
                let active = browser.filter == .color(color)
                FilterChip(active: active, help: "Show only “\(browser.label(for: color))”") { browser.filter = .color(color) } label: {
                    HStack(spacing: 4) {
                        Circle().fill(color.color).frame(width: 9, height: 9)
                        if active { Text(browser.label(for: color)).font(.system(size: 11)).lineLimit(1) }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func emptyState(shownCount: Int) -> some View {
        if searching && !browser.searching && shownCount == 0 {
            Text("Nothing in “\(browser.current?.lastPathComponent ?? "this folder")” matches “\(query)”.").font(.caption).foregroundStyle(.secondary)
        } else if browser.filter != nil && shownCount == 0 {
            Text("Nothing matches.").font(.caption).foregroundStyle(.secondary)
        } else if !flat && !browser.loading && browser.entries.isEmpty && browser.error == nil {
            Text("Nothing here yet. Use + to add a file or folder.").font(.caption).foregroundStyle(.secondary)
        }
    }

    /// Shown once to anyone with categories from a beta: they lived only in Sable's settings, and now become folders,
    /// but only when the writer says so.
    private var legacyCategoryNotice: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Categories are folders now, so Finder, iCloud, and your other Macs see them too. Sable can turn yours into folders and move what you filed under them inside.")
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button(converting ? "Making Folders…" : "Make Folders…") { confirmLegacyConversion = true }
                    .buttonStyle(.plain).foregroundStyle(Color.accentColor).disabled(converting)
                Button("Not Now") { legacyNoticeDismissed = true }.buttonStyle(.plain).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
        }
        .font(.system(size: 11)).padding(8)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .confirmationDialog("Turn your categories into folders?", isPresented: $confirmLegacyConversion, titleVisibility: .visible) {
            Button("Make Folders") { convertLegacyCategories() }
            Button("Forget the Categories") { browser.forgetLegacyCategories() }
            Button("Cancel", role: .cancel) {}
        } message: { Text(legacyConversionSummary) }
    }

    private var legacyConversionSummary: String {
        let plan = browser.legacyConversionPlan()
        let parts = plan.map { step in "\(step.folderName) (\(step.items.count) \(step.items.count == 1 ? "item" : "items"))" }
        return "Sable makes a folder for each category at the top of your writing folder: \(ListFormatter.localizedString(byJoining: parts)). Then it moves what you filed under each one inside. A snapshot of every file that moves is saved first, and anything you have open follows its file. Forget the Categories leaves every file where it is."
    }

    private func convertLegacyCategories() {
        converting = true
        Task {
            do { try await browser.convertLegacyCategories() } catch { problem = error.localizedDescription }
            converting = false
        }
    }

    private func trashNotice(_ batch: TrashBatch) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "trash").foregroundStyle(.secondary).accessibilityHidden(true)
            Text("Moved \(batch.summary) to the Trash").lineLimit(1)
            Spacer(minLength: 0)
            Button("Undo") { do { try browser.undoTrash() } catch { problem = error.localizedDescription } }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
                .accessibilityHint("Puts \(batch.summary) back where it was")
            Button { browser.dismissTrashNotice() } label: { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(.secondary)
                .accessibilityLabel("Dismiss")
        }
        .font(.system(size: 11)).padding(8)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
    }

    // MARK: Actions

    private func promptItem(_ item: NewProjectItem, in folder: URL? = nil) {
        guard let projectURL = browser.projectURL else { return }
        newProjectItem = item
        newCategory = nil
        newFolder = folder ?? FictionProject.folder(for: item, in: projectURL)
        newName = item == .chapter ? FictionProject.nextChapterName(in: projectURL) : ""
        showNewItem = true
    }

    /// The "+" on a project folder. A chapter is added straight away (numbered for you) and opened;
    /// the others ask for a name first.
    private func addToFolder(_ folder: URL, _ item: NewProjectItem) {
        guard item == .chapter, let projectURL = browser.projectURL else { promptItem(item, in: folder); return }
        do {
            let url = try browser.createProjectItem(.chapter, named: FictionProject.nextChapterName(in: projectURL), in: folder)
            switchFile(url)
        } catch { problem = error.localizedDescription }
    }

    /// Opens the project's Start Here note, writing it first if it was deleted.
    private func openGuide(in project: URL) {
        do {
            let guide = try FictionProject.ensureGuide(in: project)
            browser.reload()
            switchFile(guide)
        } catch { problem = error.localizedDescription }
    }

    /// Opens the project's Concept note, writing it first if it was deleted.
    private func openConcept(in project: URL) {
        do {
            let concept = try FictionProject.ensureConcept(in: project)
            browser.reload()
            switchFile(concept)
        } catch { problem = error.localizedDescription }
    }

    private func createProject() {
        do {
            let url = try browser.createProject(named: projectName, starterFiles: projectStarter)
            showNewProject = false
            // A new project opens on its Start Here note, which explains how everything works.
            switchFile(FictionProject.guideURL(in: url))
        } catch { showNewProject = false; problem = error.localizedDescription }
    }

    private func convertProject() {
        guard let url = convertTarget else { return }
        do { try browser.convertToRegularFolder(url) } catch { problem = error.localizedDescription }
        convertTarget = nil
    }

    private func adopt(addFolders: Bool) {
        guard let url = adoptTarget else { return }
        do { try browser.adoptAsProject(url, addStandardFolders: addFolders); browser.navigate(url) } catch { problem = error.localizedDescription }
        adoptTarget = nil
    }

    private func promptNew(_ kind: NewItemKind, in folder: URL?) {
        guard let folder else { return }
        // A folder is named in place, in the list. While searching or filtering there's no tree to name it in.
        if kind == .folder, !flat {
            do { try browser.createFolderToName(in: folder) } catch { problem = error.localizedDescription }
            return
        }
        newProjectItem = nil
        newCategory = nil
        newKind = kind
        newFolder = folder
        newName = ""
        showNewItem = true
    }

    /// New from a category's heading: made inside the category's folder.
    private func promptNew(_ kind: NewItemKind, category: DeskCategory) {
        if kind == .folder, !flat {
            do { try browser.createFolderToName(inCategory: category.id) } catch { problem = error.localizedDescription }
            return
        }
        newProjectItem = nil
        newCategory = category
        newKind = kind
        newFolder = category.url
        newName = ""
        showNewItem = true
    }

    private func createItem() {
        guard let folder = newFolder else { return }
        do {
            if let item = newProjectItem {
                let url = try browser.createProjectItem(item, named: newName, in: newFolder)
                switchFile(url)
            } else if let category = newCategory {
                let url = try browser.create(newKind, named: newName, inCategory: category.id)
                if newKind == .file { switchFile(url) }
            } else {
                let url = try browser.create(newKind, named: newName, in: folder)
                if newKind == .file { switchFile(url) }
            }
        } catch { problem = error.localizedDescription }
    }

    /// The parallel document can't go to the Trash while it's open beside the draft. Renames and moves are fine: it follows its file.
    private func parallelGuard(_ urls: [URL], action: String) -> Bool {
        guard let parallelURL, urls.contains(where: { FolderMove.isInside(parallelURL, of: $0) }) else { return true }
        problem = "Close the parallel document before \(action) it."
        return false
    }

    private func move(_ dropped: [URL], into folder: URL) {
        let urls = browser.dragSet(for: dropped)
        do { try browser.move(urls, into: folder) } catch { problem = error.localizedDescription }
    }

    private func rename(_ entry: BrowserEntry, to name: String) {
        defer { browser.renaming = nil }
        do { try browser.rename(entry, to: name) } catch { problem = error.localizedDescription }
    }

    private func includesOpenFile(_ entries: [BrowserEntry]) -> Bool {
        guard let currentURL else { return false }
        return entries.contains { FolderMove.isInside(currentURL, of: $0.url) }
    }

    /// One file goes straight to the Trash (with Undo). Several items, a folder, or the file you have open ask first.
    private func requestTrash(_ entries: [BrowserEntry]) {
        guard !entries.isEmpty, parallelGuard(entries.map(\.url), action: "trashing") else { return }
        if entries.count > 1 || entries.contains(where: \.isDirectory) || includesOpenFile(entries) { pendingTrash = entries }
        else { performTrash(entries) }
    }

    private func performTrash(_ entries: [BrowserEntry]) {
        pendingTrash = []
        // A file open in another window stays put, checked before anything here changes.
        let current = currentURL?.standardizedFileURL
        let openElsewhere = NSDocumentController.shared.documents.compactMap(\.fileURL).filter { $0.standardizedFileURL != current }
        let protected = [parallelURL].compactMap { $0 } + openElsewhere
        if let blocked = browser.trashBlocker(entries, protecting: protected) {
            problem = blocked.isDirectory ? "“\(blocked.displayName)” holds a file that is open in another window. Close it there first."
                                          : "“\(blocked.displayName)” is open in another window. Close it there first."
            return
        }
        // The open file can't be trashed out from under the editor, so the page becomes blank first.
        if includesOpenFile(entries) { releaseCurrentDocument() }
        do { try browser.trash(entries, protecting: protected) } catch { problem = error.localizedDescription }
    }

    private var trashTitle: String {
        pendingTrash.count == 1 ? "Move “\(pendingTrash[0].displayName)” to the Trash?" : "Move \(pendingTrash.count) items to the Trash?"
    }
    private var trashMessage: String {
        var parts: [String] = []
        if includesOpenFile(pendingTrash) { parts.append("The file you have open is included, so Sable will switch to a blank page. Unsaved changes to it won’t be kept.") }
        if pendingTrash.contains(where: \.isDirectory) { parts.append("Folders go with everything inside them.") }
        parts.append("You can undo right afterward, or restore them from the Trash later.")
        return parts.joined(separator: " ")
    }

    /// Dropping a chapter onto another in the Manuscript folder reorders them; anything else moves as before.
    private func dropOnRow(_ urls: [URL], _ entry: BrowserEntry) {
        if let dragged = urls.first, urls.count == 1, browser.selectedURLs.count <= 1, browser.isChapter(entry.url), browser.isChapter(dragged),
           dragged.deletingLastPathComponent().standardizedFileURL.path == entry.url.deletingLastPathComponent().standardizedFileURL.path {
            do { try browser.reorderChapter(dragged, onto: entry.url) } catch { problem = error.localizedDescription }
            return
        }
        move(urls, into: entry.isDirectory ? entry.url : entry.url.deletingLastPathComponent())
    }

    // MARK: Keyboard

    private func handleKey(_ press: KeyPress, rows: [BrowserRow]) -> KeyPress.Result {
        guard browser.renaming == nil, !rows.isEmpty else { return .ignored }
        let index = rows.firstIndex { $0.entry.url == browser.selection }
        let selected = index.map { rows[$0].entry }
        switch press.key {
        case .downArrow:
            if press.modifiers.contains(.shift) { browser.extendSelection(by: 1) }
            else { browser.selection = rows[min((index ?? -1) + 1, rows.count - 1)].entry.url }
        case .upArrow:
            if press.modifiers.contains(.shift) { browser.extendSelection(by: -1) }
            else { browser.selection = rows[max((index ?? rows.count) - 1, 0)].entry.url }
        case .rightArrow:
            guard let selected, selected.isDirectory, !selected.isProject, !flat, !browser.expanded.contains(selected.url) else { return .ignored }
            browser.toggle(selected.url)
        case .leftArrow:
            guard let selected, !flat else { return .ignored }
            if selected.isDirectory, browser.expanded.contains(selected.url) { browser.toggle(selected.url) }
            else if let parent = rows.first(where: { $0.entry.url == selected.url.deletingLastPathComponent() }) { browser.selection = parent.entry.url }
            else { return .ignored }
        case .return:
            guard let selected else { return .ignored }
            if press.modifiers.contains(.shift) { browser.renaming = selected.url }
            else if !selected.isDirectory { switchFile(selected.url) }
            else if flat || selected.isProject { browser.navigate(selected.url) }
            else { browser.toggle(selected.url) }
        case .delete:
            guard press.modifiers.contains(.command) else { return .ignored }
            let chosen = browser.selectedEntries.isEmpty ? [selected].compactMap { $0 } : browser.selectedEntries
            guard !chosen.isEmpty else { return .ignored }
            requestTrash(chosen)
        case .escape:
            guard browser.selection != nil || !browser.selectedURLs.isEmpty else { return .ignored }
            browser.selection = nil
        default:
            guard press.modifiers.contains(.command), press.characters == "a" else { return .ignored }
            browser.selectAllDisplayed()
        }
        return .handled
    }
}

private struct NewProjectSheet: View {
    @Binding var name: String
    @Binding var starter: Bool
    let location: String
    let create: () -> Void
    let cancel: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "books.vertical").font(.largeTitle).foregroundStyle(.secondary).accessibilityHidden(true)
            Text("New Fiction Project").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text("Creates a folder in “\(location)” with Manuscript, Characters, Locations, World, Notes, and Images inside. It’s all ordinary Markdown files, so any editor can open it.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextField("Project name", text: $name).textFieldStyle(.roundedBorder).onSubmit(create).accessibilityLabel("Project name")
            Toggle("Add a sample chapter, character, and location", isOn: $starter)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: cancel).keyboardShortcut(.cancelAction)
                Button("Create Project", action: create).keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }.padding(24).frame(width: 400)
    }
}

private struct FilterChip<Label: View>: View {
    let active: Bool
    let help: String
    let action: () -> Void
    @ViewBuilder let label: Label
    var body: some View {
        Button(action: action) {
            label.frame(minWidth: 16, minHeight: 16).padding(.horizontal, 6).padding(.vertical, 2)
                .background(active ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.06), in: Capsule())
                .overlay(Capsule().strokeBorder(active ? Color.accentColor.opacity(0.6) : .clear, lineWidth: 1))
        }.buttonStyle(.plain).help(help)
            .accessibilityLabel(help)
            .accessibilityAddTraits(active ? .isSelected : [])
    }
}

private struct BreadcrumbChip: View {
    let url: URL
    let isCurrent: Bool
    let navigate: () -> Void
    let drop: ([URL], URL) -> Void
    @State private var targeted = false
    var body: some View {
        Button(url.lastPathComponent, action: navigate)
            .foregroundStyle(isCurrent ? .primary : .secondary)
            .font(.system(size: 12, weight: isCurrent ? .semibold : .regular))
            .padding(.horizontal, 4).padding(.vertical, 2)
            .background(targeted ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 5))
            .help(isCurrent ? url.path : "\(url.path) — drop items here to move them")
            .accessibilityLabel(url.lastPathComponent)
            .accessibilityValue(isCurrent ? "Current folder" : "")
            .accessibilityHint(isCurrent ? "" : "Shows this folder")
            .disabled(isCurrent)
            .dropDestination(for: URL.self) { urls, _ in drop(urls, url); return true } isTargeted: { targeted = $0 }
    }
}

private struct BrowserRowView: View {
    @EnvironmentObject private var browser: FolderBrowser
    let entry: BrowserEntry
    let depth: Int
    let currentURL: URL?
    let showPath: Bool
    let parallelURL: URL?
    let switchFile: (URL) -> Void
    let showParallel: (URL) -> Void
    let promptNew: (NewItemKind, URL?) -> Void
    let dropOnRow: ([URL], BrowserEntry) -> Void
    let rename: (BrowserEntry, String) -> Void
    let trash: ([BrowserEntry]) -> Void
    let showCard: (URL) -> Void
    let convertProject: (URL) -> Void
    let adoptFolder: (URL) -> Void
    let newCategory: () -> Void
    let addToFolder: (URL, NewProjectItem) -> Void
    /// Files the item under a category (moving it into the category's folder), or back out with nil.
    let fileUnder: (URL, String?) -> Void
    @AppStorage("sidebarCompact") private var compact = false
    @AppStorage("sidebarShowIcons") private var showIcons = true
    @AppStorage("sidebarShowExtensions") private var showExtensions = false
    @AppStorage("sidebarShowModified") private var showModified = false
    @AppStorage("sidebarShowWords") private var showWords = false
    @State private var hovering = false
    @State private var dropTargeted = false
    @State private var draft = ""
    @FocusState private var editing: Bool

    private var mark: MarkColor? { browser.color(of: entry.url) }
    private var expanded: Bool { browser.expanded.contains(entry.url) && !showPath }
    private var isParallel: Bool { parallelURL?.standardizedFileURL == entry.url.standardizedFileURL }
    private var isCurrent: Bool { currentURL?.standardizedFileURL == entry.url.standardizedFileURL }
    private var isSelected: Bool { browser.selectedURLs.contains(entry.url) }
    private var cardKind: CardKind? { browser.cardKind(of: entry) }
    /// The kind of thing a "+" on this folder would add (chapter, character, location, world note).
    private var addItem: NewProjectItem? { entry.isDirectory && inProject ? browser.projectItem(forFolder: entry.url) : nil }
    private var inProject: Bool { browser.projectURL != nil }
    private var isMarkdown: Bool { MarkdownFileTypes.isMarkdown(entry.url) }
    private var isRenaming: Bool { browser.renaming == entry.url }
    /// Dropping on a folder moves into it; dropping on a file moves next to it.
    private var dropFolder: URL { entry.isDirectory ? entry.url : entry.url.deletingLastPathComponent() }
    private var title: String { showExtensions ? entry.name : entry.displayName }
    private var parentPath: String? {
        guard showPath, let root = browser.root, let key = FolderMarks.key(for: entry.url.deletingLastPathComponent(), in: root) else { return nil }
        return key
    }
    private var detail: String? {
        var parts: [String] = []
        if let parentPath { parts.append(parentPath) }
        if showWords, !entry.isDirectory, let counted = browser.wordCounts[entry.url] { parts.append("\(counted.words.formatted()) words") }
        if showModified, let modified = entry.modified {
            parts.append(modified.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 4) {
            if isRenaming { renameField } else { rowLabel }
            if entry.isDirectory, !isRenaming, hovering { addMenu }
            if let cardKind, !isRenaming, hovering {
                Button { showCard(entry.url) } label: {
                    Image(systemName: "rectangle.stack.person.crop").font(.system(size: 11)).foregroundStyle(Color.secondary).frame(width: 22, height: 20)
                }.buttonStyle(.plain)
                .help("Show this \(cardKind.title.lowercased()) as a card").accessibilityLabel("Show \(title) as a card")
            }
            if !entry.isDirectory && !isCurrent && !isRenaming && (hovering || isParallel) {
                Button { showParallel(entry.url) } label: {
                    Image(systemName: isParallel ? "rectangle.split.2x1.fill" : "rectangle.split.2x1")
                        .font(.system(size: 11)).foregroundStyle(isParallel ? Color.accentColor : Color.secondary)
                        .frame(width: 22, height: 20)
                }.buttonStyle(.plain)
                .help(isParallel ? "Open beside your draft" : "Open beside current document")
                .accessibilityLabel(isParallel ? "\(title) is open beside your draft" : "Open \(title) beside current document")
            }
        }
        .font(.system(size: 12)).padding(compact ? 4 : 7).padding(.leading, CGFloat(min(depth, 10)) * 12)
        .background(rowBackground, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(dropTargeted ? Color.accentColor : .clear, lineWidth: 1.5))
        // The whole row, padding included, answers a click and starts a drag. A tap rather than a Button, because a
        // Button keeps the mouse-down to itself and only the edges around it could start a drag. The hover buttons
        // still take their own clicks, and the rename field keeps its own.
        .contentShape(RoundedRectangle(cornerRadius: 6))
        .gesture(TapGesture().onEnded(open), including: isRenaming ? .subviews : .all)
        .onHover { hovering = $0 }
        .draggable(entry.url)
        .dropDestination(for: URL.self) { urls, _ in dropOnRow(urls, entry); return true } isTargeted: { dropTargeted = $0 }
        .task(id: showWords) { if showWords { browser.loadWordCount(for: entry) } }
        .contextMenu { menu }
    }

    /// ⌘-click and ⇧-click build a selection; a plain click selects the row and opens it. The second click of a
    /// double-click does nothing more, so a folder opens rather than opening and closing again.
    private func open() {
        let event = NSApp.currentEvent
        if let event, [.leftMouseDown, .leftMouseUp].contains(event.type), event.clickCount > 1 { return }
        let flags = event?.modifierFlags ?? []
        browser.click(entry.url, command: flags.contains(.command), shift: flags.contains(.shift))
        if flags.contains(.command) || flags.contains(.shift) { return }
        if !entry.isDirectory { switchFile(entry.url) }
        else if showPath || entry.isProject { browser.navigate(entry.url) }
        else { browser.toggle(entry.url) }
    }

    private var rowLabel: some View {
        HStack(spacing: 8) {
            if entry.isProject {
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary).frame(width: 10)
                Image(systemName: "books.vertical.fill").foregroundStyle(Color.accentColor)
            } else if entry.isDirectory {
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary).frame(width: 10)
                if showIcons { Image(systemName: "folder.fill").foregroundStyle(mark?.color ?? Color.secondary.opacity(0.7)) }
            } else if showIcons {
                Image(systemName: cardKind?.symbol ?? "doc.text").foregroundStyle(.secondary).padding(.leading, 18)
            } else {
                Color.clear.frame(width: 10, height: 1)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).lineLimit(1).fontWeight(isCurrent ? .medium : .regular)
                if entry.isProject && detail == nil { Text("Fiction Project").font(.system(size: 10)).foregroundStyle(.secondary) }
                if let detail { Text(detail).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 0)
            if browser.isPinned(entry.url) { Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(.secondary) }
            if let mark, !showIcons || !entry.isDirectory {
                Circle().fill(mark.color).frame(width: 7, height: 7).help(browser.label(for: mark))
            }
            if browser.loadingFolders.contains(entry.url) { ProgressView().controlSize(.mini) }
        }
        // One element per row: its name, what it is and its state as the value, and the buttons that only show on hover
        // as actions, so nothing here needs the pointer.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(spokenState)
        .accessibilityHint(spokenHint)
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(isCurrent || isSelected ? .isSelected : [])
        .accessibilityAction { open() }
        .accessibilityActions { rowActions }
    }

    /// What a screen reader says after the name: the kind of item and its state.
    private var spokenState: String {
        var parts: [String] = []
        if entry.isProject { parts.append("Fiction Project") }
        else if entry.isDirectory { parts.append(showPath ? "folder" : (expanded ? "folder, expanded" : "folder, collapsed")) }
        else if let cardKind { parts.append("\(cardKind.title.lowercased()) card file") }
        if isCurrent { parts.append("open for writing") }
        if isParallel { parts.append("open beside your draft") }
        if browser.isPinned(entry.url) { parts.append("pinned") }
        if let mark { parts.append("marked \(browser.label(for: mark))") }
        if let detail { parts.append(detail) }
        return parts.joined(separator: ", ")
    }
    private var spokenHint: String {
        if !entry.isDirectory { return "Opens this file for writing" }
        if showPath || entry.isProject { return "Shows this folder in the desk" }
        return expanded ? "Collapses the folder" : "Expands the folder"
    }

    @ViewBuilder private var rowActions: some View {
        if entry.isDirectory {
            if let addItem { Button(addItem.title) { addToFolder(entry.url, addItem) } }
            Button("New Markdown file here") { promptNew(.file, entry.url) }
            Button("New folder here") { promptNew(.folder, entry.url) }
            if !entry.isProject { Button("Focus on this folder") { browser.navigate(entry.url) } }
        } else {
            if !isCurrent { Button("Open beside current document") { showParallel(entry.url) } }
            if inProject && isMarkdown { Button("Show as card") { showCard(entry.url) } }
        }
        if browser.isChapter(entry.url) {
            let names = browser.chapterNames(in: entry.url.deletingLastPathComponent())
            let index = names.firstIndex(of: entry.name) ?? 0
            if index > 0 { Button("Move chapter up") { try? browser.moveChapter(entry.url, to: index - 1) } }
            if index < names.count - 1 { Button("Move chapter down") { try? browser.moveChapter(entry.url, to: index + 1) } }
        }
        Button("Rename") { browser.selection = entry.url; browser.renaming = entry.url }
        if !browser.isManuscript(entry.url) { Button(browser.isPinned(entry.url) ? "Unpin" : "Pin to top") { browser.togglePin(entry.url) } }
        Button("Move to Trash") { trash(browser.trashTargets(for: entry)) }
    }

    /// The quiet "+" on a hovered folder: a small menu, so a file and a folder are equally near and nothing has to be
    /// remembered. A folder that holds chapters, characters, or the like lists that first.
    private var addMenu: some View {
        Menu {
            if let addItem { Button(addItem.title + (addItem == .chapter ? "" : "…")) { addToFolder(entry.url, addItem) } }
            Button("New Markdown File…") { promptNew(.file, entry.url) }
            Button("New Folder") { promptNew(.folder, entry.url) }
        } label: {
            Image(systemName: "plus.circle").font(.system(size: 12))
                .foregroundStyle(addItem == nil ? Color.secondary : Color.accentColor).frame(width: 22, height: 20)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("Add to this folder").accessibilityLabel("Add to this folder")
    }

    private var renameField: some View {
        HStack(spacing: 8) {
            Image(systemName: entry.isDirectory ? "folder.fill" : "doc.text").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Name", text: $draft)
                .textFieldStyle(.roundedBorder).focused($editing)
                .accessibilityLabel("New name for \(title)")
                .accessibilityHint("Press Return to rename, Escape to cancel")
                .onSubmit { rename(entry, draft) }
                .onExitCommand { browser.renaming = nil }
                .onChange(of: editing) { _, focused in if !focused && isRenaming { browser.renaming = nil } }
        }
        .onAppear { draft = entry.isDirectory ? entry.name : (showExtensions ? entry.name : entry.displayName); editing = true }
    }

    @ViewBuilder
    private var menu: some View {
        if entry.isProject {
            Button("Open Project") { browser.navigate(entry.url) }
            Button("New Markdown File in This Project…") { promptNew(.file, entry.url) }
            Button("New Folder in This Project") { promptNew(.folder, entry.url) }
            Button("Convert to Regular Folder…") { convertProject(entry.url) }
            Divider()
        } else if entry.isDirectory {
            Button("Focus on This Folder") { browser.navigate(entry.url) }
            if let addItem { Button(addItem.title + " Here" + (addItem == .chapter ? "" : "…")) { addToFolder(entry.url, addItem) } }
            Button("New Markdown File in This Folder…") { promptNew(.file, entry.url) }
            Button("New Folder in This Folder") { promptNew(.folder, entry.url) }
            if !inProject { Button("Make Fiction Project…") { adoptFolder(entry.url) } }
            if browser.canManageCategories { categoryMenu }
        } else {
            Button("Switch to This File") { switchFile(entry.url) }
            Button("Open Beside Current Document") { showParallel(entry.url) }.disabled(isCurrent)
            if inProject && isMarkdown {
                Button("Show as Card") { showCard(entry.url) }
            }
            if browser.canManageCategories { categoryMenu }
        }
        if browser.isChapter(entry.url) { chapterMenu }
        Divider()
        Button("Rename") { browser.selection = entry.url; browser.renaming = entry.url }
        Menu("Color") {
            ForEach(MarkColor.allCases, id: \.self) { color in
                Button { browser.setColor(color, for: entry.url) } label: {
                    Label { Text(browser.label(for: color) + (mark == color ? " ✓" : "")) } icon: { Image(nsImage: color.swatch) }
                }
            }
            if mark != nil { Divider(); Button("Remove Color") { browser.setColor(nil, for: entry.url) } }
        }
        if browser.isManuscript(entry.url) {
            Button("Always Pinned (Manuscript)") {}.disabled(true)
        } else {
            Button(browser.isPinned(entry.url) ? "Unpin" : "Pin to Top") { browser.togglePin(entry.url) }
        }
        Divider()
        Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) }
        let targets = browser.trashTargets(for: entry)
        Button(targets.count > 1 ? "Move \(targets.count) Items to Trash" : "Move to Trash", role: .destructive) { trash(targets) }
    }

    /// Reordering without dragging, for chapters in the Manuscript folder.
    @ViewBuilder
    private var chapterMenu: some View {
        let names = browser.chapterNames(in: entry.url.deletingLastPathComponent())
        let index = names.firstIndex(of: entry.name) ?? 0
        Divider()
        Button("Move Chapter Up") { try? browser.moveChapter(entry.url, to: index - 1) }.disabled(index == 0)
        Button("Move Chapter Down") { try? browser.moveChapter(entry.url, to: index + 1) }.disabled(index >= names.count - 1)
        Button("Move Chapter to Top") { try? browser.moveChapter(entry.url, to: 0) }.disabled(index == 0)
        Button("Move Chapter to End") { try? browser.moveChapter(entry.url, to: names.count - 1) }.disabled(index >= names.count - 1)
    }

    /// The same filing that dragging onto a category header does, for anyone who prefers a menu.
    private var categoryMenu: some View {
        let assigned = browser.categoryID(of: entry)
        return Menu("Category") {
            ForEach(browser.categories) { category in
                Button(category.name + (assigned == category.id ? " ✓" : "")) { fileUnder(entry.url, category.id) }.disabled(assigned == category.id)
            }
            if !browser.categories.isEmpty { Divider() }
            if assigned != nil { Button("Remove from Category") { fileUnder(entry.url, nil) } }
            Button("New Category…", action: newCategory)
        }
    }

    private var rowBackground: Color {
        if dropTargeted { return Color.accentColor.opacity(0.18) }
        if isCurrent { return Color.accentColor.opacity(0.14) }
        if isSelected { return Color.primary.opacity(0.08) }
        if entry.isDirectory, let mark { return mark.color.opacity(0.10) }
        return .clear
    }
}
