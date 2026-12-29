import SwiftUI
import AppKit
import Combine

/// The World workspace: one page at a time from everything outside Manuscript, while the draft stays open, untouched,
/// behind it. A page here is its own document with its own undo, so nothing typed in World can reach the chapter, and
/// the chapter's caret, scroll, and undo are where they were on the way back.
@MainActor
final class WorldModel: ObservableObject {
    enum Page {
        case timeline
        case file(ParallelDocument)
    }

    @Published private(set) var showing = false
    @Published private(set) var page: Page?
    /// The sentence waiting in the draft.
    @Published private(set) var draftLine: String?
    /// The project World was last opened on.
    private(set) var project: URL?
    let commands = EditorCommands()
    /// What the File menu does while World is up.
    let fileMenu = WorldFileMenu()
    /// The page being given a new name.
    @Published var renaming: RenameRequest?
    /// Counts headings changed along with a file's name, so World's list reads them again.
    @Published private(set) var headingsChanged = 0
    private var place = PagePlace()
    /// Where the writer was on each page they have had open.
    private var places: [String: PageAnchor] = [:]
    /// The page to come back to: a file, or nil for the timeline.
    private var lastFile: FileTrail?

    var document: ParallelDocument? { if case let .file(document)? = page { return document } else { return nil } }
    var url: URL? { document?.fileURL }
    var onTimeline: Bool { if case .timeline? = page { return true } else { return false } }

    init() {
        fileMenu.rename = { [weak self] in if let self, let url = self.url { self.askToRename(url) } }
        fileMenu.canRename = { [weak self] in self?.url != nil }
    }

    /// Where a page opens. Each page has its own: the page being left is still drawn once more after the next one is
    /// chosen, and would take a place meant for that one.
    func place(for document: ParallelDocument) -> PagePlace? { document === self.document ? place : nil }

    /// Brings World up. With nothing particular to open it shows the page the writer left, or the Story Timeline.
    func enter(_ project: URL, draft: EditorCommands, resuming: Bool, completion: @escaping (Error?) -> Void) {
        if self.project?.standardizedFileURL != project.standardizedFileURL { lastFile = nil }
        self.project = project
        if let editor = draft.editor { draftLine = DraftLine.text(in: editor.string, at: editor.selectedRange().location) }
        showing = true
        guard resuming, page == nil else { return }
        if var last = lastFile {
            _ = last.follow()
            if FileManager.default.fileExists(atPath: last.url.path) { return open(last.url, host: draft.editor?.window, completion: completion) }
        }
        page = .timeline
    }

    /// Opens a page. `range` lands on a particular heading or match; `atEnd` is for a page that was only just made.
    func open(_ url: URL, at range: NSRange? = nil, atEnd: Bool = false, host: NSWindow?, completion: @escaping (Error?) -> Void) {
        if self.url?.standardizedFileURL.path == url.standardizedFileURL.path {
            if let range { commands.jump(to: range) } else { focusPage() }
            return completion(nil)
        }
        putAway { [weak self] failure in
            guard let self else { return }
            if let failure { return completion(failure) }
            do {
                let document = try ParallelDocument.open(url: url, host: host)
                document.catchUpWithFile()
                let length = (document.text as NSString).length
                let place = PagePlace()
                if let range {
                    place.waiting = PageAnchor(offset: range.location, below: 120, caret: range.location)
                } else if let known = self.places[url.standardizedFileURL.path] {
                    place.waiting = known
                } else {
                    place.waiting = PageAnchor(offset: 0, below: 1_000, caret: atEnd ? length : WorldContents.bodyStart(of: document.text))
                }
                self.place = place
                self.lastFile = FileTrail(url)
                self.page = .file(document)
                completion(nil)
            } catch {
                self.page = .timeline
                completion(error)
            }
        }
    }

    func openTimeline(completion: @escaping (Error?) -> Void) {
        putAway { [weak self] failure in
            if failure == nil { self?.lastFile = nil; self?.page = .timeline }
            completion(failure)
        }
    }

    /// Back to the draft, at once. The page is saved on the way; if that fails it stays open here with its words.
    func leave(completion: @escaping (Error?) -> Void) {
        showing = false
        putAway(completion: completion)
    }

    /// Saves and closes the open page. If it can't be saved it stays open, so nothing is lost.
    func putAway(completion: @escaping (Error?) -> Void) {
        guard let document else { page = nil; return completion(nil) }
        commands.flushText()
        if let url = document.fileURL, let editor = commands.editor {
            let top = editor.topLine()
            places[url.standardizedFileURL.path] = PageAnchor(offset: top?.character ?? 0, below: top?.below ?? 0, caret: editor.selectedRange().location)
        }
        guard document.isDocumentEdited else {
            page = nil
            document.close()
            return completion(nil)
        }
        document.saveParallel { [weak self] error in
            if let error { return completion(error) }
            guard let self else { return document.close() }
            // Another request may have finished putting it away already.
            if self.document === document { self.page = nil }
            document.close()
            completion(nil)
        }
    }

    // MARK: Rename

    /// `headingToo` is false for a page that is open for editing in Draft, whose words aren't World's to change.
    func askToRename(_ url: URL, headingToo: Bool = true) {
        var text: String?
        if headingToo {
            if isOpen(url), let document { commands.flushText(); text = document.text }
            else { text = try? String(contentsOf: url, encoding: .utf8) }
        }
        renaming = RenameRequest(url: url, text: text)
    }

    /// Renames the file, then, if asked, its heading. If the file can't be renamed the heading isn't touched.
    func rename(_ url: URL, to name: String, heading: Bool, in browser: FolderBrowser, completion: @escaping (Error?) -> Void) {
        let open = isOpen(url)
        if open { commands.flushText() }
        let target: URL
        do { target = try browser.rename(BrowserEntry(url: url, isDirectory: false), to: name) } catch { return completion(error) }
        guard heading else { return completion(nil) }
        let title = target.deletingPathExtension().lastPathComponent
        if open, let document, let editor = commands.editor {
            if let range = WorldContents.headingRange(in: editor.string) { editor.change(range, to: title) }
            commands.flushText()
            // Undo files the change when this pass of the event loop ends, and marks the page edited again. Saving after
            // that leaves it marked saved.
            return DispatchQueue.main.async { [weak self] in
                document.saveParallel { error in
                    self?.headingsChanged += 1
                    completion(error)
                }
            }
        }
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    let text = try SafeFile.readText(target)
                    guard let range = WorldContents.headingRange(in: text) else { return }
                    guard try SafeFile.replaceText(at: target, ifStill: text, with: (text as NSString).replacingCharacters(in: range, with: title)) else { throw HeadingRenameError() }
                }.value
                headingsChanged += 1
                completion(nil)
            } catch { completion(error) }
        }
    }

    private func isOpen(_ url: URL) -> Bool { self.url?.standardizedFileURL.path == url.standardizedFileURL.path }

    func focusPage() {
        guard let editor = commands.editor else { return }
        editor.window?.makeFirstResponder(editor)
    }
}

struct HeadingRenameError: LocalizedError {
    var errorDescription: String? { "The file was renamed, but its heading wasn’t, because something else changed the file at the same moment." }
}

/// The File menu's own items act on the window's document, which is the chapter hidden behind World. While World is up they
/// come here instead: Rename… renames the page on screen, and the rest wait for Draft.
@MainActor
final class WorldFileMenu: NSObject, NSMenuItemValidation {
    var rename: () -> Void = {}
    var canRename: () -> Bool = { false }

    @objc func renameDocument(_ sender: Any?) { rename() }
    @objc func moveDocument(_ sender: Any?) {}
    @objc func duplicateDocument(_ sender: Any?) {}
    @objc func saveDocumentAs(_ sender: Any?) {}
    @objc func revertDocumentToSaved(_ sender: Any?) {}
    @objc func browseDocumentVersions(_ sender: Any?) {}

    func validateMenuItem(_ item: NSMenuItem) -> Bool { item.action == #selector(renameDocument(_:)) && canRename() }
}

struct WorldPage<Paper: View>: View {
    @ObservedObject var world: WorldModel
    let project: URL
    let paper: Paper
    let editor: (ParallelDocument) -> NativeEditor
    let open: (URL, NSRange) -> Void
    let back: () -> Void
    let rename: (_ url: URL, _ name: String, _ heading: Bool) -> Void
    @State private var newName = ""
    @AppStorage("writingTheme") private var themeName = "graphite"

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Color(nsColor: WritingTheme.named(themeName).background)
                paper
                WorldBackstop(menu: world.fileMenu).id(world.onTimeline)
                switch world.page {
                case let .file(document)?:
                    WorldFilePage(document: document, project: project, world: world, editor: editor).id(ObjectIdentifier(document))
                case .timeline?:
                    StoryTimelinePage(project: project, open: open)
                case nil:
                    Color.clear
                }
            }
            if let document = world.document { ParallelNotices(document: document) }
            Divider().opacity(0.5)
            footer
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("World")
        .onChange(of: world.renaming) { _, asking in
            if let asking { newName = asking.name }
        }
        .alert("Rename File", isPresented: Binding(get: { world.renaming != nil }, set: { if !$0 { world.renaming = nil } }), presenting: world.renaming) { request in
            TextField("Name", text: $newName)
            if request.heading == nil {
                Button("Rename") { rename(request.url, newName, false) }
            } else if request.headingMatches {
                Button("Rename File and Heading") { rename(request.url, newName, true) }
                Button("Rename File Only") { rename(request.url, newName, false) }
            } else {
                Button("Rename File Only") { rename(request.url, newName, false) }
                Button("Rename File and Heading") { rename(request.url, newName, true) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { request in
            if let heading = request.heading { Text("The heading on this page is “\(heading)”.") }
        }
    }

    /// The way back, always in the same place, with the sentence that is waiting there.
    private var footer: some View {
        HStack(spacing: 12) {
            Button(action: back) {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.left").font(.system(size: 9, weight: .semibold))
                    Text("Back to your draft").fontWeight(.medium).fixedSize()
                    if let line = world.draftLine { Text("“\(line)”").italic().lineLimit(1).truncationMode(.head) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Go back to the word you left (⌃⌘1)")
            .accessibilityLabel("Back to your draft").accessibilityValue(world.draftLine ?? "")
            Spacer(minLength: 0)
            if let document = world.document { WorldSaveState(document: document) }
        }
        .font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 18).padding(.vertical, 12)
        .background(WritingTheme.named(themeName).chromeColor)
    }
}

/// A character, place, or note, as a full page. A card with a picture shows it above the words.
private struct WorldFilePage: View {
    @ObservedObject var document: ParallelDocument
    let world: WorldModel
    let editor: (ParallelDocument) -> NativeEditor
    @StateObject private var card: CardModel
    @AppStorage("notebookMode") private var notebook = false
    private let poll = Timer.publish(every: 1, tolerance: 0.2, on: .main, in: .common).autoconnect()

    init(document: ParallelDocument, project: URL, world: WorldModel, editor: @escaping (ParallelDocument) -> NativeEditor) {
        self.document = document
        self.world = world
        self.editor = editor
        _card = StateObject(wrappedValue: CardModel(url: document.fileURL ?? project, projectRoot: project))
    }

    var body: some View {
        VStack(spacing: 0) {
            if let image = card.image {
                HStack(spacing: 14) {
                    Image(nsImage: image).resizable().scaledToFill().frame(width: 76, height: 76)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityLabel("Portrait of \(card.info?.title ?? "this character")")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(card.info?.title ?? "").font(.system(size: 15, weight: .semibold)).lineLimit(1)
                        if let subtitle = card.info?.subtitle, !subtitle.isEmpty { Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1) }
                    }
                }
                .frame(maxWidth: .infinity).padding(.top, 28).padding(.bottom, notebook ? 16 : 4)
                // The ruled page starts below the portrait, so give it a top edge.
                if notebook { Divider().padding(.bottom, 10) }
            }
            editor(document)
        }
        .onAppear {
            card.refresh(liveText: document.text)
            DispatchQueue.main.async { world.focusPage() }
        }
        .onChange(of: document.text) { _, text in card.refresh(liveText: text) }
        .whileInUse(poll) {
            document.checkWhereabouts()
            if document.isBehindFile { world.commands.flushText(); document.catchUpWithFile() }
        }
    }
}

private struct WorldSaveState: View {
    @ObservedObject var document: ParallelDocument
    @State private var edited = false
    private let poll = Timer.publish(every: 0.5, tolerance: 0.1, on: .main, in: .common).autoconnect()

    var body: some View {
        Button { document.saveParallel() } label: { Text(edited ? "Unsaved changes" : "Saved") }
            .buttonStyle(.plain).help("Save this page (⌘S)").accessibilityHint("Saves this page")
            .whileInUse(poll) { if edited != document.isDocumentEdited { edited = document.isDocumentEdited } }
    }
}

/// Holds the keyboard when World shows something that can't be typed in. The draft is still open underneath, and without
/// this a stray ⌘Z would undo words in it unseen.
private struct WorldBackstop: NSViewRepresentable {
    let menu: WorldFileMenu
    func makeNSView(context: Context) -> WorldBackstopView {
        let view = WorldBackstopView()
        view.pageMenu = menu
        return view
    }
    func updateNSView(_ view: WorldBackstopView, context: Context) {}
}

private final class WorldBackstopView: NSView {
    var pageMenu: NSObject?
    private let nothingToUndo = UndoManager()
    override var undoManager: UndoManager? { nothingToUndo }
    override var acceptsFirstResponder: Bool { true }
    override func supplementalTarget(forAction action: Selector, sender: Any?) -> Any? {
        if let pageMenu, pageMenu.responds(to: action) { return pageMenu }
        return super.supplementalTarget(forAction: action, sender: sender)
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        setAccessibilityElement(false)
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            // Only takes the keyboard from the page underneath, never from a World page that already has it.
            if !(window.firstResponder is WritingTextView) || (window.firstResponder as? WritingTextView)?.isEditable == false { window.makeFirstResponder(self) }
        }
    }
}
