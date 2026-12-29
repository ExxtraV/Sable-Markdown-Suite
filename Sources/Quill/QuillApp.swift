import SwiftUI
import Combine
import UniformTypeIdentifiers
import QuillCore

extension UTType {
    static let markdownDocument = UTType(importedAs: "net.daringfireball.markdown", conformingTo: .plainText)
}

struct MarkdownDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.markdownDocument, .plainText] }
    static var writableContentTypes: [UTType] { [.markdownDocument] }
    var text = ""

    init() {}
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let value = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        text = value
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

@main
struct QuillApp: App {
    @NSApplicationDelegateAdaptor(QuillAppDelegate.self) private var appDelegate
    @StateObject private var updater = AppUpdater()
    @StateObject private var browser = FolderBrowser()
    init() {
        LaunchBehavior.register()
        // Turning pre-1.0 categories into folders moves files, so it saves a safety snapshot of them first.
        FolderBrowser.safetySnapshot = { root, files in
            _ = try Revisions.create(name: "Before turning categories into folders", kind: .safety, root: root, files: files)
        }
        #if QUILL_PREVIEW
        let previewBrowser = FolderBrowser()
        if let folder = Bundle.main.resourceURL?.appendingPathComponent("Examples") {
            try? previewBrowser.choose(folder)
        }
        _browser = StateObject(wrappedValue: previewBrowser)
        #endif
    }
    var body: some Scene {
        DocumentGroup(newDocument: MarkdownDocument()) { file in
            WritingView(document: file.$document, fileURL: file.fileURL)
                .environmentObject(browser)
        }
        .commands {
            WritingCommands(light: Edition.isLight, openSampleProject: { SampleProjectOpener.open(browser: browser) })
            CommandGroup(replacing: .newItem) {
                Button("New Markdown File") { SingleDocumentCoordinator.shared.newDocument() }
                    .keyboardShortcut("n")
                Button("Open Markdown File…") { SingleDocumentCoordinator.shared.chooseDocument() }
                    .keyboardShortcut("o")
                if !Edition.isLight {
                    Button("Open Fiction Project…") { FictionProjectOpener.open(browser: browser) }
                        .keyboardShortcut("o", modifiers: [.command, .shift])
                    RecentProjectsMenu(browser: browser)
                }
            }
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…", action: updater.check).disabled(!updater.canCheck)
            }
            CommandMenu("Markdown") {
                Button("Bold") { send(#selector(WritingTextView.markBold(_:))) }.keyboardShortcut("b")
                Button("Italic") { send(#selector(WritingTextView.markItalic(_:))) }.keyboardShortcut("i")
                Button("Link") { send(#selector(WritingTextView.markLink(_:))) }.keyboardShortcut("k")
                Button("Strikethrough") { send(#selector(WritingTextView.markStrikethrough(_:))) }.keyboardShortcut("x", modifiers: [.command, .shift])
                Button("Inline Code") { send(#selector(WritingTextView.markCode(_:))) }.keyboardShortcut("k", modifiers: [.command, .shift])
                Button("Leave Formatting") { send(#selector(WritingTextView.exitFormatting(_:))) }.keyboardShortcut("\\", modifiers: [.command])
                Divider()
                Button("Heading (cycle # ## ###)") { send(#selector(WritingTextView.markHeading(_:))) }.keyboardShortcut("h", modifiers: [.command, .shift])
                Button("Quote") { send(#selector(WritingTextView.markQuote(_:))) }.keyboardShortcut("q", modifiers: [.command, .option])
                Button("Bulleted List") { send(#selector(WritingTextView.markBulletList(_:))) }.keyboardShortcut("8", modifiers: [.command, .shift])
                Button("Numbered List") { send(#selector(WritingTextView.markNumberedList(_:))) }.keyboardShortcut("7", modifiers: [.command, .shift])
                Button("Task List") { send(#selector(WritingTextView.markTaskList(_:))) }.keyboardShortcut("9", modifiers: [.command, .shift])
                Button("Scene Break") { send(#selector(WritingTextView.markSceneBreak(_:))) }.keyboardShortcut("l", modifiers: [.command, .shift])
                Divider()
                Button("Paste as Markdown") { send(#selector(WritingTextView.pasteAsMarkdown(_:))) }.keyboardShortcut("v", modifiers: [.command, .control])
            }
        }
        Window("Sentence Structure", id: "sentence-options") { SentenceOptions(showsNames: !Edition.isLight) }
            .windowResizability(.contentSize)
        Window("Markdown Cheat Sheet", id: "markdown-cheat-sheet") { MarkdownCheatSheet() }
            .windowResizability(.contentMinSize)
        Window("Report a Bug", id: "report-a-bug") { BugReportView() }
            .windowResizability(.contentSize)
        Settings { PreferencesView(updater: updater).environmentObject(browser) }
    }
    private func send(_ selector: Selector) {
        NSApp.sendAction(selector, to: nil, from: nil)
    }
}

struct WritingView: View {
    @Binding var document: MarkdownDocument
    let fileURL: URL?
    @EnvironmentObject private var browser: FolderBrowser
    @AppStorage("reviewProse") private var review = true
    @AppStorage("reviewWords") private var words = Prose.defaultWords
    @AppStorage("fontSize") private var fontSize = 19.0
    @AppStorage("fontFamily") private var fontFamily = "Charter"
    @AppStorage("lineSpacing") private var lineSpacing = 0.28
    @AppStorage("notebookMode") private var notebook = false
    @AppStorage("pageWidth") private var pageWidth = 680.0
    @AppStorage("sessionGoal") private var sessionGoal = 500
    @AppStorage(WritingGoal.enabledKey) private var deadlineGoalEnabled = false
    @AppStorage(WritingGoal.storageKey) private var deadlineGoal = ""
    @AppStorage(WritingGoal.showInFooterKey) private var showGoalInFooter = false
    /// "1,204 / 1,667 today" for the deadline goal, or nil when there's none to show. Recomputed when words are banked.
    @State private var goalFooter: String?
    @AppStorage("showWritingDesk") private var sidebar = true
    @AppStorage(DeskQuieting.storageKey) private var deskFades = true
    @AppStorage("toolbarEdge") private var toolbarEdgeName = ToolbarEdge.top.rawValue
    @AppStorage("toolbarAutoHide") private var toolbarAutoHide = true
    @AppStorage("toolbarEnabled") private var toolbarEnabled = true
    @AppStorage("sidebarWidth") private var sidebarWidth = 270.0
    @State private var sidebarDragStart: Double?
    @State private var resizeCursorActive = false
    @State private var showToolbarOptions = false
    @State private var showToolbarCustomizer = false
    @AppStorage("edgeShading") private var edgeShading = true
    @AppStorage("edgeStrength") private var edgeStrength = 0.65
    @AppStorage("themeParticles") private var arcaneParticles = true
    @AppStorage("themeParticles-starfall") private var starfallParticles = true
    @AppStorage("themeParticles-cosmic") private var cosmicParticles = true
    @AppStorage("themeParticles-fireplace") private var fireplaceParticles = true
    @AppStorage("toolbarTools") private var toolbarTools = ToolbarLayout.defaultToken
    @StateObject private var commands = EditorCommands()
    @AppStorage("writingTheme") private var themeName = "graphite"
    @AppStorage("focusStyle") private var focusStyle = "gradient"
    @AppStorage("typewriterMode") private var typewriterMode = "room"
    @AppStorage("nameHighlights") private var nameHighlights = true
    @AppStorage("nameStyle") private var nameStyle = "shimmer"
    @AppStorage("nameCharacters") private var nameCharacters = true
    @AppStorage("nameLocations") private var nameLocations = true
    @AppStorage("nameLore") private var nameLore = true
    @StateObject private var cardIndex = SceneIndexModel()
    @AppStorage("editorZoom") private var zoom = 1.0
    @StateObject private var saveFeedback = SaveFeedback()
    @State private var needsSetup = false
    @State private var edited = false
    @State private var hasSavedFile = false
    private let savePoll = Timer.publish(every: 0.5, tolerance: 0.1, on: .main, in: .common).autoconnect()
    @State private var reading = false
    @State private var place = PagePlace()
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @ObservedObject private var assistive = AssistiveTechnology.shared
    @AppStorage("syntaxClasses") private var syntaxClasses = 0
    @AppStorage("wordColorVersion") private var colorVersion = 0
    @AppStorage("spellCheckEnabled") private var spellCheckEnabled = true
    @State private var focus = false
    @State private var showStyle = false
    @State private var showHelp = false
    @State private var choosingFolder = false
    @State private var parallelURL: URL?
    /// The reference pane's file, so the pane follows it when it is renamed or moved.
    @State private var parallelTrail: FileTrail?
    /// Changes only when the reference pane shows a different file, not when its file is renamed under it.
    @State private var parallelSession = UUID()
    @State private var pendingSwitchURL: URL?
    @State private var pendingParallelURL: URL?
    @State private var closeParallelRequest: UUID?
    @State private var startingWords: Int?
    @State private var bankedWords = 0
    /// The word count this document was at the moment last measured, so only forward progress is banked to the daily record.
    @State private var historyBaseline: Int?
    @State private var activeURL: URL?
    /// Whether the open file is still where it was, or has been moved to the Trash or deleted outside Sable.
    @State private var whereabouts = FileWhereabouts.inPlace
    /// Where the open file last was in its own folder, so it can be put back if it lands in the Trash.
    @State private var lastPlacedURL: URL?
    /// Where the open file is in the Trash, once the page has let go of it.
    @State private var trashedURL: URL?
    /// Whether the open file was gone on the last look. A renamed file is followed a moment later, so only a file
    /// that stays gone is called deleted.
    @State private var goneOnLastLook = false
    @State private var openCards: [OpenCard] = []
    @State private var tagSceneSignal = 0
    @State private var exportSource: ExportSource?
    @State private var findRequest: FindRequest?
    @State private var revisionsRequest: RevisionsRequest?
    /// The World workspace. The draft stays open behind it.
    @StateObject private var world = WorldModel()
    /// What to do in World once the reference pane has saved and closed.
    @State private var pendingWorld: (() -> Void)?
    /// The reference pane's file, to bring back with the draft.
    @State private var paneTrail: FileTrail?
    /// Draft is moving to a chapter so World can have the page Draft was showing. That isn't a reason to leave World.
    @State private var settingDraftAside = false
    @State private var lookingUp = false
    @AppStorage("autoSnapshots") private var autoSnapshots = true
    @State private var importMessage: String?
    @State private var scrivenerImport: ScrivenerImportRequest?
    @AppStorage("dimMarkers") private var dimMarkers = true
    @AppStorage("smartTypography") private var smartTypography = false
    @AppStorage("sceneTagsPlacement") private var sceneTagsPlacement = "bottom"
    @State private var errorMessage: String?
    @AppStorage(RecentFiles.enabledKey) private var showRecentTab = false
    @AppStorage(RecentFiles.storageKey) private var recentOpens = ""
    @AppStorage(RecentProjects.storageKey) private var recentProjects = ""
    @AppStorage(DefaultAppOffer.askedKey) private var askedToBeDefault = false
    @State private var offeringDefault = false

    /// The editor counts as you type, so the status bar never has to count a whole manuscript itself.
    private var count: Int { commands.words(in: document.text) }
    /// Banks the words added since the last measurement to today's writing record, ignoring any decrease.
    private func recordWritingProgress(_ text: String) {
        let now = commands.words(in: text)
        defer { historyBaseline = now }
        guard let previous = historyBaseline, now > previous else { return }
        WritingHistory.add(now - previous)
        refreshGoalFooter()
    }
    private func refreshGoalFooter() {
        guard deadlineGoalEnabled, showGoalInFooter, let goal = WritingGoal.decode(deadlineGoal) else { goalFooter = nil; return }
        goalFooter = WritingGoal.footerText(goal.progress(history: WritingHistory.load()))
    }
    private var sessionWords: Int { bankedWords + max(0, count - (startingWords ?? count)) }
    /// The saved width, kept within what the desk can lay out: an older, narrower width is lifted to the minimum.
    private var deskWidth: Double { min(420, max(240, sidebarWidth)) }
    /// Whether the writing desk is out. The lightweight editor has no desk.
    private var deskShown: Bool { sidebar && !Edition.isLight }
    private var inWorld: Bool { world.showing && browser.projectURL != nil }
    /// The editor the writer is looking at.
    private var activeCommands: EditorCommands { inWorld ? world.commands : commands }
    private var colorScheme: ColorScheme? { WritingTheme.named(themeName).dark ? .dark : .light }

    var body: some View {
        workspace
            .frame(minWidth: (deskShown ? deskWidth + 440 : 560) + (parallelURL == nil ? 0 : 370), minHeight: 520)
            .preferredColorScheme(colorScheme)
            .tint(.gray)
            .onAppear(perform: prepareWorkspace)
            .onAppear(perform: refreshGoalFooter)
            .onChange(of: deadlineGoal) { _, _ in refreshGoalFooter() }
            .onChange(of: showGoalInFooter) { _, _ in refreshGoalFooter() }
            .onChange(of: deadlineGoalEnabled) { _, _ in refreshGoalFooter() }
            .sheet(isPresented: $needsSetup) { folderSetup }
            .sheet(isPresented: $showStyle) { writingStyleSheet }
            .sheet(isPresented: $showToolbarCustomizer) { ToolbarCustomizer(stored: $toolbarTools, close: { showToolbarCustomizer = false }, light: Edition.isLight) }
            .focusedSceneValue(\.writingActions, writingActions)
            .background(WindowConfigurator())
            // The editor hands typing to `document.text` in batches; the typing signal marks the document edited at once.
            // Keyed on the editor's revision, not the text: comparing two versions of a novel on every update is slow.
            .onChange(of: commands.stats?.revision) { _, _ in saveFeedback.message = ""; edited = true; recordWritingProgress(document.text) }
            .onReceive(commands.typing) { _ in
                if !edited { edited = true }
                if !saveFeedback.message.isEmpty { saveFeedback.message = "" }
            }
            .whileInUse(savePoll) { updateSaveState(); followMovedFiles() }
            .onChange(of: browser.movesMade) { _, _ in followMovedFiles() }
            .onChange(of: parallelURL) { _, url in
                if parallelTrail?.url != url { parallelTrail = url.map(FileTrail.init) }
            }
            .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder], allowsMultipleSelection: false, onCompletion: handleFolderImport)
            .alert("That didn’t work", isPresented: errorPresented) {
                Button("OK") { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
    }

    private var workspace: some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                writingDesk.frame(width: deskWidth).overlay(alignment: .trailing) { sidebarResizeHandle }
                Divider()
            }
            .modifier(QuietWhileTyping(typing: activeCommands.typing, enabled: deskShown && deskFades && (!reading || inWorld)))
            .offset(x: deskShown ? 0 : -(deskWidth + 1))
            .frame(width: deskShown ? deskWidth + 1 : 0, alignment: .leading)
            .clipped()
            .allowsHitTesting(deskShown)
            .accessibilityHidden(!deskShown)
            ZStack {
                // Never taken down: the chapter's caret, scroll, and undo wait here while World is up.
                HSplitView {
                    editorPanel.frame(minWidth: 420)
                    parallelPane
                }
                .opacity(inWorld ? 0 : 1).allowsHitTesting(!inWorld).accessibilityHidden(inWorld)
                if inWorld, let project = browser.projectURL { worldPanel(project) }
            }
        }
        .quietAnimation(.smooth(duration: 0.3), value: deskShown)
        .onChange(of: inWorld) { _, value in
            Announce.say(value ? "World" : "Draft")
            // The title bar names the window's document, the chapter, and can rename it. In World that's the wrong page.
            if let window = commands.editor?.window {
                window.titleVisibility = value ? .hidden : .visible
                // An alert in World makes the window lose track of the icon and arrow. Naming its file afresh brings them back.
                if !value, let file = window.representedURL {
                    window.representedURL = nil
                    window.representedURL = file
                    window.windowController?.synchronizeWindowTitleWithDocumentName()
                }
                for button in [NSWindow.ButtonType.documentIconButton, .documentVersionsButton] { window.standardWindowButton(button)?.isHidden = value }
            }
            guard !value, !reading, let editor = commands.editor else { return }
            DispatchQueue.main.async { editor.window?.makeFirstResponder(editor) }
        }
        .onDisappear { world.putAway { _ in } }
        .sheet(isPresented: $offeringDefault) {
            // Counted as asked only once it is on screen, so a window that closes first doesn't use up the question.
            DefaultAppOffer(close: { offeringDefault = false }).onAppear { askedToBeDefault = true }
        }
    }

    /// A thin strip on the desk's edge; drag it to make the desk wider or narrower. VoiceOver adjusts it up and down
    /// like a slider.
    private var sidebarResizeHandle: some View {
        Color.clear.frame(width: 8).contentShape(Rectangle())
            .accessibilityElement()
            .accessibilityLabel("Writing desk width")
            .accessibilityValue("\(Int(deskWidth)) points")
            .accessibilityHint("Swipe up to widen the desk, down to narrow it.")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: sidebarWidth = min(420, deskWidth + 20)
                case .decrement: sidebarWidth = max(240, deskWidth - 20)
                @unknown default: break
                }
            }
            .onHover { inside in
                if inside && !resizeCursorActive { NSCursor.resizeLeftRight.push(); resizeCursorActive = true }
                else if !inside && resizeCursorActive { NSCursor.pop(); resizeCursorActive = false }
            }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { drag in
                    let start = sidebarDragStart ?? deskWidth
                    sidebarDragStart = start
                    sidebarWidth = min(420, max(240, start + drag.translation.width))
                }
                .onEnded { _ in sidebarDragStart = nil })
    }

    private var writingDesk: some View {
        VStack(spacing: 0) {
            if inWorld, let project = browser.projectURL {
                WorldDesk(world: world, project: project, draftURL: activeURL, open: { openInWorld($0, atEnd: $1) }, openTimeline: startStoryTimeline)
            } else {
                draftDesk
            }
            if browser.projectURL != nil {
                Divider()
                WorkspaceSwitch(inWorld: inWorld) { $0 ? goToWorld() : goToDraft() }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var draftDesk: some View {
        WritingSidebar(
            text: commands.liveText(document.text),
            commands: commands,
            chooseFolder: { choosingFolder = true },
            currentURL: activeURL,
            switchFile: openFile,
            showParallel: showParallelDocument,
            parallelURL: parallelURL,
            showCard: showCard,
            releaseCurrentDocument: releaseCurrentDocument,
            exportManuscript: startManuscriptExport,
            exportDocument: startDocumentExport,
            showRevisions: { startRevisions(saving: false) },
            openProject: { FictionProjectOpener.show($0, browser: browser) }
        )
    }

    @ViewBuilder
    private var parallelPane: some View {
        if let parallelURL {
            ParallelMarkdownPane(
                url: parallelURL,
                closeRequest: closeParallelRequest,
                close: closeParallelDocument,
                didClose: completeParallelClose,
                hostWindow: commands.editor?.window
            )
            .id(parallelSession)
        }
    }

    private var folderSetup: some View {
        WritingFolderSetup(exploreSample: { SampleProjectOpener.open(browser: browser) }).environmentObject(browser)
    }

    private var writingStyleSheet: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Writing Style").font(.title3.weight(.semibold)).accessibilitySectionHeading()
                Spacer()
                Button("Done") { showStyle = false }.keyboardShortcut(.defaultAction)
            }.padding(.horizontal, 20).padding(.vertical, 14)
            Divider()
            Form { WritingStyleControls(showsSceneTags: !Edition.isLight) }.formStyle(.grouped)
        }
        .frame(width: 540, height: 660)
        .onExitCommand { showStyle = false }
    }

    private var writingActions: WritingActions {
        WritingActions(
            reading: { if !inWorld { reading.toggle() } },
            focus: { focus.toggle() },
            style: { showStyle = true },
            sentences: { openWindow(id: "sentence-options") },
            tagScene: { tagSceneSignal += 1 },
            exportManuscript: startManuscriptExport,
            exportDocument: startDocumentExport,
            canExportManuscript: browser.projectURL != nil,
            findInProject: startFindInProject,
            importDocument: startImport,
            importScrivener: startScrivenerImport,
            revisions: { startRevisions(saving: false) },
            saveSnapshot: { startRevisions(saving: true) },
            storyTimeline: startStoryTimeline,
            lookUp: { if lookingUp { endLookUp() } else { lookingUp = browser.projectURL != nil } },
            customizeToolbar: { showToolbarCustomizer = true },
            inWorld: inWorld,
            goToDraft: { goToDraft() },
            goToWorld: { goToWorld() }
        )
    }

    private var cardDock: some View {
        CardDock(cards: $openCards, reservedCorner: reservedSceneCorner, dimIdleCards: focus && !reading, writingRoot: browser.root, activeURL: activeURL, liveText: commands.liveText(document.text),
                 onEditBeside: showParallelDocument,
                 onOpenInEditor: openFile,
                 onSetField: setCardField,
                 onProblem: { errorMessage = $0 })
    }

    private var sceneLayer: some View {
        SceneTagsLayer(activeURL: activeURL, liveText: commands.liveText(document.text), typing: commands.typing, editSignal: tagSceneSignal, focusDim: focus && !reading,
                       openCard: showCard, setTags: setSceneTags, createCard: createSceneCard, index: cardIndex)
    }

    /// Cards stack clear of the scene strip when it sits in a corner.
    private var reservedSceneCorner: CardCorner? {
        guard browser.projectURL != nil else { return nil }
        switch sceneTagsPlacement {
        case "topLeading": return .topLeading
        case "topTrailing": return .topTrailing
        case "bottomLeading": return .bottomLeading
        case "bottomTrailing": return .bottomTrailing
        default: return nil
        }
    }

    /// Scene tags are edited in the open chapter itself, so they undo like any other change and never race the file on disk.
    private func setSceneTags(_ kind: CardKind, _ names: [String]) {
        commands.flushText()
        document.text = SceneTags.setting(names, for: kind, in: document.text)
    }

    /// A tag with no card yet: create the card. Nothing opens, so you stay in the chapter; the chip simply becomes solid.
    private func createSceneCard(_ kind: CardKind, _ name: String) {
        let item: NewProjectItem
        switch kind { case .character: item = .character; case .location: item = .location; case .lore: item = .lore }
        do { try browser.createProjectItem(item, named: name) } catch { errorMessage = error.localizedDescription }
    }

    /// Opens the export sheet for the whole manuscript. A chapter that's open with unsaved changes is exported as it stands on screen.
    private func startManuscriptExport() {
        guard let projectURL = browser.projectURL else { return }
        commands.flushText()
        var unsaved: [String: String] = [:]
        if let url = activeURL, browser.isChapter(url), let path = browser.chapterPath(of: url) { unsaved[path] = document.text }
        exportSource = .manuscript(project: projectURL, title: browser.project?.title ?? projectURL.lastPathComponent, unsaved: unsaved)
    }

    /// What revisions look at: every chapter of a Fiction Project, or the document that is open.
    private func revisionScope() -> RevisionScope? {
        commands.flushText()
        // The desk can show a project the open file isn't in (a file opened from Finder), so the file decides.
        let place = activeURL.map { Revisions.place(forOpen: $0, project: browser.projectURL, writingFolder: browser.writingFolder) }
        switch place {
        case let .project(project)?:
            let files = ProjectSearch.markdownFiles(in: FictionProject.folder(for: .chapter, in: project))
            return RevisionScope(root: project, files: files, chapterOrder: browser.project?.chapterOrder, isProject: true, openURL: activeURL, openText: document.text)
        case let .writingFolder(root)?, let .besideFile(root)?:
            guard let url = activeURL else { return nil }
            return RevisionScope(root: root, files: [url], chapterOrder: nil, isProject: false, openURL: url, openText: document.text)
        case nil:
            // An unsaved document has no file yet; the desk's project, if any, still has chapters to keep.
            guard let project = browser.projectURL else { return nil }
            let files = ProjectSearch.markdownFiles(in: FictionProject.folder(for: .chapter, in: project))
            return RevisionScope(root: project, files: files, chapterOrder: browser.project?.chapterOrder, isProject: true, openURL: nil, openText: document.text)
        }
    }

    private func startRevisions(saving: Bool) {
        guard let scope = revisionScope() else {
            importMessage = "Save this document first; revisions keep copies of files, and this one isn't a file yet."
            return
        }
        revisionsRequest = RevisionsRequest(scope: scope, saving: saving)
    }

    /// Once a day, when the manuscript has changed, keeps a snapshot without being asked.
    private func takeDailySnapshot() async {
        // Only a Fiction Project is kept automatically; a file from elsewhere never gets a folder dropped beside it unasked.
        guard !Edition.isLight, autoSnapshots, browser.projectURL != nil, let scope = revisionScope(), scope.isProject else { return }
        let root = scope.root, files = scope.files, order = scope.chapterOrder
        _ = await Task.detached(priority: .utility) { Revisions.automaticIfDue(root: root, files: files, chapterOrder: order) }.value
    }

    /// Opens Find & Replace across the Fiction Project, or the writing folder outside one.
    private func startFindInProject() {
        guard let root = browser.projectURL ?? browser.root else {
            importMessage = "Find & Replace across files looks through a writing folder, which you haven’t set up. Use ⌘F to find in this file, or choose a writing folder in Settings."
            return
        }
        commands.flushText()
        findRequest = FindRequest(root: root, openURL: activeURL, openText: document.text)
    }

    private func openSearchHit(_ url: URL, _ range: NSRange) {
        findRequest = nil
        jumpTo(url, range)
    }

    /// Opens the Story Timeline, reading the Fiction Project's Outline folder.
    private func startStoryTimeline() {
        guard browser.projectURL != nil else {
            importMessage = "The Story Timeline reads the Outline folder of a Fiction Project. Open one first, or create one from File → New Fiction Project."
            return
        }
        goToWorld { world.openTimeline { errorMessage = $0?.localizedDescription } }
    }

    // MARK: Draft and World

    /// The page World opens on is the one the writer left there, unless `then` opens another.
    private func goToWorld(then open: (() -> Void)? = nil) {
        guard !Edition.isLight, let project = browser.projectURL else { return }
        settingDraftAside = false
        if inWorld { open?(); return }
        commands.flushText()
        lookingUp = false
        let enter = {
            world.enter(project, draft: commands, resuming: open == nil) { errorMessage = $0?.localizedDescription }
            open?()
        }
        paneTrail = parallelTrail
        if parallelURL == nil { return enter() }
        // The pane saves and closes first, so one file is never open for editing in two places.
        pendingWorld = enter
        pendingSwitchURL = nil
        pendingParallelURL = nil
        closeParallelRequest = UUID()
    }

    private func goToDraft(restoringPane: Bool = true) {
        settingDraftAside = false
        guard world.showing else { return }
        lookingUp = false
        world.leave { failure in
            if let failure { errorMessage = "The page in World couldn’t be saved, so it is still open there. \(failure.localizedDescription)" }
            guard restoringPane, var pane = paneTrail else { return }
            _ = pane.follow()
            paneTrail = nil
            if FileManager.default.fileExists(atPath: pane.url.path) { showParallelDocument(pane.url) }
        }
    }

    /// Chapters, and files outside the project, open in Draft. Everything else in the project opens in World.
    private func openFile(_ url: URL) {
        if !Edition.isLight, browser.isInProject(url), browser.chapterPath(of: url) == nil {
            openInWorld(url)
        } else {
            goToDraft(restoringPane: false)
            switchPrimaryDocument(to: url)
        }
    }

    private func openInWorld(_ url: URL, at range: NSRange? = nil, atEnd: Bool = false) {
        let show = {
            goToWorld { world.open(url, at: range, atEnd: atEnd, host: commands.editor?.window) { errorMessage = $0?.localizedDescription } }
        }
        // One file is never open for editing twice. If Draft has this very page, or a file from outside the project,
        // Draft goes to the first chapter.
        guard activeURL?.standardizedFileURL.path == url.standardizedFileURL.path || !browser.isInProject(activeURL) else { return show() }
        guard let manuscript = browser.manuscriptURL,
              let chapter = ManuscriptStats.paths(in: manuscript, order: browser.project?.chapterOrder).first(where: ManuscriptStats.isChapterFile) else {
            // No chapter to go to: open it on the page there is.
            goToDraft(restoringPane: false)
            return switchPrimaryDocument(to: url)
        }
        settingDraftAside = true
        commands.flushText()
        commands.switchTo(manuscript.appendingPathComponent(chapter)) { error in
            settingDraftAside = false
            if let error { errorMessage = error.localizedDescription } else { show() }
        }
    }

    private func worldPanel(_ project: URL) -> some View {
        let edge = toolbarEdge
        let reserve: CGFloat = (effectiveAutoHide || !toolbarEnabled) ? 0 : 68
        return WorldPage(world: world, project: project, paper: paper,
                         editor: { page in
                             var editor = pageEditor(Binding(get: { page.text }, set: { page.edit($0) }), world.commands)
                             editor.documentUndoManager = page.undoManager
                             editor.editingDocument = page
                             editor.saveAction = { page.saveParallel() }
                             editor.place = world.place(for: page)
                             editor.pageMenu = world.fileMenu
                             return editor
                         },
                         open: { openInWorld($0, at: $1) }, back: { goToDraft() },
                         rename: { url, name, heading in
                             world.rename(url, to: name, heading: heading, in: browser) { failure in
                                 // After the box that asked has gone, so this one isn't swallowed by it.
                                 if let failure { DispatchQueue.main.async { errorMessage = failure.localizedDescription } }
                             }
                         })
            .padding(.top, edge == .top ? reserve : 0)
            .padding(.leading, edge == .left ? reserve : 0)
            .padding(.trailing, edge == .right ? reserve : 0)
            .overlay { hoverToolbar.accessibilitySortPriority(3) }
            .overlay { lookUpLayer.accessibilitySortPriority(4) }
    }

    /// Goes to `url`, in whichever workspace it belongs to, then moves the caret to `range` and shows it.
    private func jumpTo(_ url: URL, _ range: NSRange) {
        if url.standardizedFileURL != activeURL?.standardizedFileURL, browser.isInProject(url), browser.chapterPath(of: url) == nil {
            return openInWorld(url, at: range)
        }
        goToDraft(restoringPane: false)
        if url.standardizedFileURL == activeURL?.standardizedFileURL {
            commands.jump(to: range)
        } else {
            commands.switchTo(url) { error in
                errorMessage = error?.localizedDescription
                if error == nil { DispatchQueue.main.async { commands.jump(to: range) } }
            }
        }
    }

    /// Turns a Word, Google Docs, RTF, OpenDocument, or web page file into a new Markdown file and opens it.
    private func startImport() {
        let panel = NSOpenPanel()
        panel.title = "Import a Document"
        panel.message = "Choose a Word, RTF, OpenDocument, HTML, or text file. A Markdown copy is added to your writing folder; the original isn't changed."
        panel.prompt = "Import"
        panel.allowedContentTypes = RichTextMarkdown.importTypes.compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let source = panel.url else { return }
        do {
            let markdown = try RichTextMarkdown.importDocument(at: source)
            let folder = browser.projectURL.map { FictionProject.folder(for: .chapter, in: $0) } ?? browser.current ?? browser.root
                ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let destination = try DocumentImport.write(markdown, named: source, in: folder)
            browser.reload()
            commands.switchTo(destination) { errorMessage = $0?.localizedDescription }
        } catch {
            importMessage = "Could not import “\(source.lastPathComponent)”: \(error.localizedDescription)"
        }
    }

    /// Reads a Scrivener project and shows what importing it would make. Nothing is written until the writer agrees.
    private func startScrivenerImport() {
        do {
            scrivenerImport = try ScrivenerImportStarter.choose()
        } catch {
            importMessage = error.localizedDescription
        }
    }

    /// Puts the new Fiction Project on the desk and opens its first chapter (or the import report, with no chapters).
    private func openImported(_ project: URL) {
        if let writing = browser.writingFolder, FolderMove.isInside(project, of: writing) {
            browser.endVisit()
            browser.reload()
        } else {
            // Outside the writing folder the desk can only show it for now, so say how to find it again.
            browser.visit(project)
            if let writing = browser.writingFolder {
                importMessage = "“\(project.lastPathComponent)” is saved outside your writing folder, so the desk is showing it only for now. File → Open Fiction Project… brings it back any time. To keep it with your other projects, move it into “\(writing.lastPathComponent)” in Finder."
            }
        }
        let first = ScrivenerImportWriter.firstChapter(in: project) ?? project.appendingPathComponent(ScrivenerImportPlanner.reportName)
        commands.flushText()
        commands.switchTo(first) { errorMessage = $0?.localizedDescription }
    }

    private func startDocumentExport() {
        if inWorld, let page = world.document {
            world.commands.flushText()
            exportSource = .document(title: page.fileURL?.deletingPathExtension().lastPathComponent ?? "Untitled", markdown: page.text, url: page.fileURL)
            return
        }
        let name = activeURL?.deletingPathExtension().lastPathComponent ?? "Untitled"
        commands.flushText()
        exportSource = .document(title: name, markdown: document.text, url: activeURL)
    }

    /// Empties the editor so the file it has open can be moved to the Trash.
    private func releaseCurrentDocument() {
        guard let source = commands.editor?.window?.windowController?.document as? NSDocument else { return }
        SingleDocumentCoordinator.shared.detach(source, using: commands)
    }

    /// Shows a file as a floating card, or brings its card forward if it's already open.
    private func showCard(_ url: URL) {
        if let index = openCards.firstIndex(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) {
            openCards[index].pinned = true
            return
        }
        // Spread new cards across the top corners first so they don't pile up.
        let loads = Dictionary(grouping: openCards, by: \.corner).mapValues(\.count)
        let corner = [CardCorner.topTrailing, .topLeading, .bottomTrailing, .bottomLeading].min { (loads[$0] ?? 0) < (loads[$1] ?? 0) } ?? .topTrailing
        withQuietAnimation { openCards.append(OpenCard(url: url, corner: corner)) }
    }

    /// The look-up box, over the page until a card is chosen or it is put away. In World the page itself opens.
    @ViewBuilder private var lookUpLayer: some View {
        if lookingUp, let project = browser.projectURL {
            LookUpPanel(project: project, cards: cardIndex.cards, show: { url in endLookUp(); if inWorld { openInWorld(url) } else { showCard(url) } }, close: endLookUp)
        }
    }

    /// Puts the look-up box away and the keyboard back on the page, at the same word.
    private func endLookUp() {
        lookingUp = false
        if let editor = activeCommands.editor { DispatchQueue.main.async { editor.window?.makeFirstResponder(editor) } }
    }

    /// Edits one front-matter field. When the card's file is the open document the change goes through the
    /// document itself, so it can be undone and never fights the editor over the file on disk.
    private func setCardField(_ key: String, _ value: String, _ url: URL) {
        if activeURL?.standardizedFileURL == url.standardizedFileURL {
            commands.flushText()
            document.text = FrontMatter.setting(key, to: value, in: document.text)
        } else {
            // Off the main thread: if the file is open elsewhere, it saves first, and that can need the main thread.
            Task {
                let failure = await Task.detached { () -> String? in
                    do { try CardStore.setField(key, to: value, in: url); return nil } catch { return error.localizedDescription }
                }.value
                if let failure { errorMessage = failure }
            }
        }
    }

    /// Dark themes shade toward the edges of the page when that is on.
    private var shadedPage: Bool { edgeShading && !flatPage && WritingTheme.named(themeName).edgeColor != nil }
    /// Increase Contrast and Reduce Transparency get a flat page: no edge shading and no drifting motes behind the words.
    private var flatPage: Bool { reduceTransparency || contrast == .increased }
    /// A theme with particles wants the page painted behind the text even if edge shading itself is off.
    private var wantsPaperBehindText: Bool { shadedPage || (showsParticles && !flatPage) }
    /// Whether the chosen theme has particles and its own "Faint drifting particles" setting is on.
    private var showsParticles: Bool {
        let theme = WritingTheme.named(themeName)
        guard theme.particles else { return false }
        switch theme.particlesSetting {
        case "themeParticles": return arcaneParticles
        case "themeParticles-cosmic": return cosmicParticles
        case "themeParticles-fireplace": return fireplaceParticles
        default: return starfallParticles
        }
    }

    private var toolbarEdge: ToolbarEdge { ToolbarEdge(rawValue: toolbarEdgeName) ?? .top }
    /// The toolbar stays put for anyone using VoiceOver or Full Keyboard Access, who can't summon it with the pointer.
    private var effectiveAutoHide: Bool { toolbarAutoHide && !assistive.keepsToolbarVisible }

    private var hoverToolbar: some View {
        let edge = toolbarEdge
        return HoverToolbar(edge: edge, enabled: toolbarEnabled, autoHide: effectiveAutoHide, keepOpen: showToolbarOptions) {
            AnyLayout(edge.vertical ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 2))) {
                let tools = ToolbarLayout.tools(from: toolbarTools, light: Edition.isLight)
                ForEach(Array(tools.enumerated()), id: \.element.id) { index, tool in
                    if index > 0, tools[index - 1].group != tool.group { barDivider }
                    toolButton(tool)
                }
                if !tools.isEmpty { barDivider }
                BarButton(icon: "ellipsis", label: "Toolbar options", detail: "Move, hide, or turn off this toolbar.", shortcut: "⌥⌘T", active: showToolbarOptions) { showToolbarOptions.toggle() }
                    .popover(isPresented: $showToolbarOptions) { toolbarOptions }
            }
        }
    }

    /// One toolbar button, wired to what it does.
    @ViewBuilder private func toolButton(_ tool: ToolbarTool) -> some View {
        let format: (Selector) -> () -> Void = { selector in { activeCommands.format(selector) } }
        BarButton(icon: toolIcon(tool), label: toolLabel(tool), detail: tool.detail, shortcut: tool.shortcut, active: toolActive(tool),
                  toggles: ToolbarLayout.switches.contains(tool.id), action: toolAction(tool.id, format))
            .disabled(inWorld ? ["reading", "tag"].contains(tool.id) : tool.editsText && reading)
    }

    private func toolIcon(_ tool: ToolbarTool) -> String { tool.id == "reading" && reading && !inWorld ? "pencil" : tool.icon }
    private func toolLabel(_ tool: ToolbarTool) -> String { tool.id == "reading" && reading && !inWorld ? "Edit" : tool.title }
    private func toolActive(_ tool: ToolbarTool) -> Bool {
        switch tool.id {
        case "desk": return sidebar
        case "focus": return focus
        case "prose": return review
        case "spelling": return spellCheckEnabled
        case "names": return nameHighlights
        default: return false
        }
    }

    private func toolAction(_ id: String, _ format: (Selector) -> () -> Void) -> () -> Void {
        switch id {
        case "desk": return { sidebar.toggle() }
        case "reading": return { reading.toggle() }
        case "style": return { showStyle.toggle() }
        case "focus": return { focus.toggle() }
        case "bold": return format(#selector(WritingTextView.markBold(_:)))
        case "italic": return format(#selector(WritingTextView.markItalic(_:)))
        case "strike": return format(#selector(WritingTextView.markStrikethrough(_:)))
        case "code": return format(#selector(WritingTextView.markCode(_:)))
        case "link": return format(#selector(WritingTextView.markLink(_:)))
        case "heading": return format(#selector(WritingTextView.markHeading(_:)))
        case "quote": return format(#selector(WritingTextView.markQuote(_:)))
        case "bullets": return format(#selector(WritingTextView.markBulletList(_:)))
        case "numbers": return format(#selector(WritingTextView.markNumberedList(_:)))
        case "tasks": return format(#selector(WritingTextView.markTaskList(_:)))
        case "scenebreak": return format(#selector(WritingTextView.markSceneBreak(_:)))
        case "sentences": return { openWindow(id: "sentence-options") }
        case "names": return { nameHighlights.toggle() }
        case "prose": return { review.toggle() }
        case "spelling": return { spellCheckEnabled.toggle() }
        case "find": return { startFindInProject() }
        case "tag": return { tagSceneSignal += 1 }
        case "export": return { if browser.projectURL != nil && !Edition.isLight { startManuscriptExport() } else { startDocumentExport() } }
        case "snapshot": return { startRevisions(saving: true) }
        case "revisions": return { startRevisions(saving: false) }
        case "import": return { startImport() }
        case "timeline": return startStoryTimeline
        default: return {}
        }
    }

    private var toolbarOptions: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Toolbar").font(.headline)
            Toggle("Show toolbar", isOn: $toolbarEnabled)
            Picker("Position", selection: $toolbarEdgeName) {
                ForEach(ToolbarEdge.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
            }.pickerStyle(.segmented).labelsHidden().disabled(!toolbarEnabled)
            Toggle("Hide when not in use", isOn: $toolbarAutoHide).disabled(!toolbarEnabled)
            Button("Customize Tools…") { showToolbarOptions = false; showToolbarCustomizer = true }.disabled(!toolbarEnabled)
            Text(!toolbarEnabled ? "The toolbar is off. Every action is still in the menus. Bring it back with ⌥⌘T."
                 : toolbarAutoHide ? "Move the pointer near the \(toolbarEdge.rawValue) edge to bring it back."
                 : "The toolbar stays put and the page makes room for it.")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(18).frame(width: 260)
    }

    /// A fixed-size rule. SwiftUI's Divider stretches across a horizontal custom layout, which made the top bar full width.
    private var barDivider: some View {
        Rectangle().fill(.separator)
            .frame(width: toolbarEdge.vertical ? 22 : 1, height: toolbarEdge.vertical ? 1 : 20)
            .padding(toolbarEdge.vertical ? .vertical : .horizontal, 5)
            .accessibilityHidden(true)
    }

    private var errorPresented: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    private func prepareWorkspace() {
        if startingWords == nil { startingWords = count }
        // Sable Lightweight asks once, on its first window, whether it should open Markdown and text files.
        // A moment after the window settles: a sheet asked for while the first window is still being set up never shows.
        if Edition.isLight && !askedToBeDefault {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                guard !askedToBeDefault, !DefaultAppOffer.claimed else { return }
                DefaultAppOffer.claimed = true
                offeringDefault = true
            }
        }
        // A window opened on a file from Finder never starts with setup: the writer came to open that file.
        needsSetup = !Edition.isLight && browser.writingFolder == nil && !browser.declinedWritingFolder && fileURL == nil
        activeURL = fileURL
        if let fileURL, FileWhereabouts.of(fileURL) == .inPlace { lastPlacedURL = fileURL }
        if let fileURL { browser.follow(fileURL) }
        let binding = $document
        commands.loadText = { [commands] text, url in
            commands.flushText()
            // A chapter opened from anywhere else (Finder, the File menu, another project) is a reason to be in Draft.
            if world.showing, !settingDraftAside { goToDraft(restoringPane: false) }
            bankedWords = sessionWords
            binding.wrappedValue.text = text
            startingWords = Prose.wordCount(text)
            historyBaseline = nil
            saveFeedback.message = ""
            activeURL = url
            lastPlacedURL = url
            trashedURL = nil
            if let url { browser.follow(url) }
            edited = false
            hasSavedFile = url != nil
        }
    }

    private func updateSaveState() {
        guard let native = commands.editor?.window?.windowController?.document as? NSDocument else { return }
        // A file in the Trash is let go of at once, before a word can be typed into it. The notice stays until the words
        // have a file again.
        if let url = native.fileURL, FileWhereabouts.of(url) == .inTrash {
            trashedURL = url
            whereabouts = .inTrash
            saveFeedback.message = ""
            native.letGoOfFile()
        }
        edited = native.isDocumentEdited
        hasSavedFile = native.fileURL != nil
        if activeURL != native.fileURL {
            activeURL = native.fileURL
            if let url = native.fileURL { browser.follow(url) }
        }
        // Only the window in front records itself as the latest file. With two windows open, each writing its own file
        // here twice a second, they took turns overwriting one another forever, and every change to the Recent list
        // rebuilt every window.
        if commands.editor?.window?.isKeyWindow == true {
            LaunchBehavior.remember(native.fileURL)
            if showRecentTab, let url = native.fileURL {
                let updated = RecentFiles.adding(url, to: recentOpens)
                if updated != recentOpens { recentOpens = updated }
            }
        }
        if native.fileURL == nil, trashedURL != nil { return }
        if trashedURL != nil { trashedURL = nil }
        let place = native.fileURL.map(FileWhereabouts.of) ?? .inPlace
        let gone = place == .missing
        defer { if goneOnLastLook != gone { goneOnLastLook = gone } }
        if gone, !goneOnLastLook { return }
        if place == .inPlace, lastPlacedURL != native.fileURL { lastPlacedURL = native.fileURL }
        if whereabouts != place { whereabouts = place }
    }

    /// Floating cards and the reference pane follow their files when they are renamed or moved, in Sable or in Finder.
    /// (The open document follows its file by itself.)
    private func followMovedFiles() {
        for index in openCards.indices {
            var file = openCards[index].file
            _ = file.follow()
            if file != openCards[index].file { openCards[index].file = file }
        }
        guard var trail = parallelTrail else { return }
        let moved = trail.follow()
        if trail != parallelTrail { parallelTrail = trail }
        if moved { parallelURL = trail.url }
    }

    /// The open file was moved to the Trash or deleted outside Sable. Its words are still on the page but have no file,
    /// so say so once, quietly, with a way out.
    @ViewBuilder private var fileNotice: some View {
        if whereabouts != .inPlace, let name = (activeURL ?? lastPlacedURL ?? trashedURL)?.deletingPathExtension().lastPathComponent {
            HStack(spacing: 10) {
                Image(systemName: whereabouts == .inTrash ? "trash" : "exclamationmark.triangle").accessibilityHidden(true)
                Text(whereabouts == .inTrash
                     ? "“\(name)” is in the Trash. Your words are still here, but they won’t be saved to a file until you put it back or save it somewhere else."
                     : "“\(name)” was deleted outside \(Edition.name). Your words are still here; save to put the file back.")
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if whereabouts == .inTrash, lastPlacedURL != nil {
                    Button("Put Back", action: putBackOpenFile).help("Move it back to where it was, and keep writing there")
                }
                if whereabouts == .missing {
                    Button("Save Again", action: saveOpenFileAgain).help("Write the file again where it was")
                }
                Button("Save As…") { openDocument?.saveAs(nil) }.help("Save it somewhere else")
            }
            .font(.system(size: 11)).padding(.horizontal, 18).padding(.vertical, 8)
            .background(Color.orange.opacity(0.14))
            .accessibilityElement(children: .contain)
        }
    }

    private var openDocument: NSDocument? { commands.editor?.window?.windowController?.document as? NSDocument }

    private func putBackOpenFile() {
        guard let document = openDocument, let trashedURL, let place = lastPlacedURL else { return }
        commands.flushText()
        document.putBack(from: trashedURL, to: place) { error in
            updateSaveState()
            if let error { errorMessage = "Could not put “\(place.lastPathComponent)” back: \(error.localizedDescription)" }
        }
    }

    private func saveOpenFileAgain() {
        guard let document = openDocument, let url = document.fileURL else { return }
        commands.flushText()
        document.save(to: url, ofType: document.fileType ?? "net.daringfireball.markdown", for: .saveOperation) { error in
            if let error { errorMessage = "Could not save “\(url.lastPathComponent)” again: \(error.localizedDescription)" }
        }
    }

    private func handleFolderImport(_ result: Result<[URL], Error>) {
        do {
            if let url = try result.get().first { try browser.choose(url) }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func switchPrimaryDocument(to url: URL) {
        if parallelURL != nil {
            pendingSwitchURL = url
            pendingParallelURL = nil
            pendingWorld = nil
            closeParallelRequest = UUID()
        } else {
            commands.switchTo(url) { errorMessage = $0?.localizedDescription }
        }
    }

    private func showParallelDocument(_ url: URL) {
        guard url.standardizedFileURL != fileURL?.standardizedFileURL else {
            errorMessage = "This file is already open for writing."
            return
        }
        guard parallelURL?.standardizedFileURL != url.standardizedFileURL else { return }
        if parallelURL == nil {
            parallelSession = UUID()
            parallelURL = url
        } else {
            pendingSwitchURL = nil
            pendingWorld = nil
            pendingParallelURL = url
            closeParallelRequest = UUID()
        }
    }

    private func closeParallelDocument() {
        closeParallelRequest = nil
        parallelURL = nil
    }

    private func completeParallelClose() {
        closeParallelRequest = nil
        if let next = pendingParallelURL {
            pendingParallelURL = nil
            parallelSession = UUID()
            parallelURL = next
            return
        }
        if let enter = pendingWorld {
            pendingWorld = nil
            return enter()
        }
        guard let target = pendingSwitchURL else { return }
        pendingSwitchURL = nil
        commands.switchTo(target) { errorMessage = $0?.localizedDescription }
    }

    /// A pinned toolbar reserves its own strip so it never covers the page; an auto-hiding one floats above it.
    private var editorPanel: some View {
        let edge = toolbarEdge
        let reserve: CGFloat = (effectiveAutoHide || !toolbarEnabled) ? 0 : 68
        // Read in this order: the toolbar, then the page, then the cards over it.
        return editorColumn
            .padding(.top, edge == .top ? reserve : 0)
            .padding(.leading, edge == .left ? reserve : 0)
            .padding(.trailing, edge == .right ? reserve : 0)
            .accessibilitySortPriority(2)
            .overlay { if !Edition.isLight { cardDock.accessibilitySortPriority(1) } }
            .overlay { if !inWorld { hoverToolbar.accessibilitySortPriority(3) } }
            .overlay { if !inWorld { lookUpLayer.accessibilitySortPriority(4) } }
            .onChange(of: browser.projectURL) { _, project in
                lookingUp = false
                if world.showing, world.project != project { goToDraft(restoringPane: false) }
            }
            .sheet(item: $exportSource) { source in ExportSheet(source: source, close: { exportSource = nil }) }
            .sheet(item: $findRequest) { request in
                FindReplaceSheet(request: request,
                                 replaceOpenText: { commands.editor?.replaceEntireText($0) },
                                 currentOpenText: { commands.editor?.string },
                                 open: openSearchHit, filesChanged: { browser.reload() }, close: { findRequest = nil })
            }
            .sheet(item: $revisionsRequest) { request in
                RevisionsSheet(request: request,
                               replaceOpenText: { commands.editor?.replaceEntireText($0) },
                               filesChanged: { browser.reload() },
                               restoreOrder: { order in if let project = browser.projectURL { try? FictionProject.setChapterOrder(order, in: project); browser.reload() } },
                               close: { revisionsRequest = nil })
            }
            .sheet(item: $scrivenerImport) { request in
                ScrivenerImportSheet(request: request, writingFolder: browser.writingFolder, finished: { project in scrivenerImport = nil; openImported(project) }, close: { scrivenerImport = nil })
            }
            .task(id: browser.projectURL) { await takeDailySnapshot() }
            .onChange(of: browser.projectURL, initial: true) { _, project in
                // Entering a project, by any road, is what makes it recent. The sample that ships with Sable isn't the writer's.
                guard !Edition.isLight, let project, project.lastPathComponent.hasPrefix(SampleProject.copyName) == false else { return }
                let updated = RecentProjects.adding(project, to: recentProjects)
                if updated != recentProjects { recentProjects = updated }
            }
            .alert("Import", isPresented: Binding(get: { importMessage != nil }, set: { if !$0 { importMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(importMessage ?? "") }
            .quietAnimation(.smooth(duration: 0.3), value: reserve)
            .quietAnimation(.smooth(duration: 0.3), value: edge)
    }

    /// The page, its edge shading, and any particles sit behind the text, so the words are never darkened.
    @ViewBuilder private var paper: some View {
        if wantsPaperBehindText {
            let theme = WritingTheme.named(themeName)
            Color(nsColor: theme.background)
            if showsParticles, let haze = theme.haze { NebulaHaze(colors: haze, opacity: theme.hazeOpacity) }
            if shadedPage, let edge = theme.edgeColor { VignetteOverlay(color: edge, strength: edgeStrength) }
            if showsParticles, let glow = theme.glow { HearthGlow(color: glow, opacity: theme.glowOpacity) }
            if showsParticles { ParticleField(colors: theme.particleColors, count: theme.particleCount, drift: theme.particleDrift, bokeh: theme.particleBokeh) }
        }
    }

    /// An editor with the writer's own look, for a page in either workspace. Prose suggestions are for the draft alone.
    private func pageEditor(_ text: Binding<String>, _ commands: EditorCommands) -> NativeEditor {
        let kinds = CardKind.allCases.filter { ($0 == .character && nameCharacters) || ($0 == .location && nameLocations) || ($0 == .lore && nameLore) }
        let names = !Edition.isLight && nameHighlights && browser.projectURL != nil
        return NativeEditor(text: text, review: false, words: words, fontSize: fontSize,
                            pageWidth: pageWidth, commands: commands, fontFamily: fontFamily,
                            lineSpacing: lineSpacing, notebook: notebook, focusParagraph: focus, focusGradient: focusStyle == "gradient", syntaxClasses: syntaxClasses,
                            colorVersion: colorVersion, spellCheckEnabled: spellCheckEnabled, typewriterMode: typewriterMode,
                            nameHighlighter: names ? cardIndex.highlighter : nil, nameShimmer: nameStyle == "shimmer", nameKinds: Set(kinds),
                            nameCards: cardIndex.cards, openNameFile: openFile,
                            dimMarkers: dimMarkers, smartTypography: smartTypography, transparentBackground: wantsPaperBehindText,
                            sidebarGesture: { sidebar.toggle() })
    }

    private var draftEditor: NativeEditor {
        var editor = pageEditor($document.text, commands)
        editor.review = review
        // While World is up nothing can be typed into the draft unseen.
        editor.readOnly = reading || inWorld
        if activeURL != nil, !browser.isInProject(activeURL) { editor.nameHighlighter = nil }
        if inWorld { editor.nameShimmer = false }
        editor.showNameCard = showCard
        editor.saveAction = { saveFeedback.save(commands.editor?.window?.windowController?.document as? NSDocument) }
        editor.place = place
        return editor
    }

    private var editorColumn: some View {
        VStack(spacing: 0) {
            ZStack {
                if !inWorld { paper }
                draftEditor
                    .opacity(reading ? 0 : 1).allowsHitTesting(!reading).accessibilityHidden(reading)
                if reading { ReadingView(text: document.text, family: fontFamily, size: fontSize, spacing: lineSpacing, width: pageWidth, transparent: wantsPaperBehindText, sidebarGesture: { sidebar.toggle() }, place: place) }
                if !Edition.isLight { sceneLayer }
            }
            .onChange(of: reading) { _, value in
                if value { commands.editor?.window?.makeFirstResponder(nil) }
                else { commands.editor?.window?.makeFirstResponder(commands.editor) }
                Announce.say(value ? "Reading mode. The Markdown marks are hidden." : "Editing mode")
            }
            fileNotice
            Divider().opacity(0.5)
            HStack(spacing: 12) {
                Text(commands.selectionWords > 0 ? "\(commands.selectionWords) of \(count) words selected" : "\(count) words")
                Text("\(Int(zoom * 100))%").accessibilityLabel("Zoom \(Int(zoom * 100)) percent")
                Button { saveFeedback.save(commands.editor?.window?.windowController?.document as? NSDocument) } label: {
                    Text(saveFeedback.message.isEmpty ? (edited ? "Unsaved changes" : (hasSavedFile ? "Saved" : "Not saved yet")) : saveFeedback.message)
                }.buttonStyle(.plain).help("Save document (⌘S)").accessibilityHint("Saves the document")
                if sessionGoal > 0 { Text("\(sessionWords) / \(sessionGoal) this session").help("Net words added since this document window opened.") }
                if let goalFooter { Text(goalFooter).help("Words written today toward your goal, against what finishes it on time.") }
                Spacer(minLength: 0)
                if focus && !reading { Image(systemName: "scope").help("Paragraph focus is on").accessibilityLabel("Paragraph focus is on") }
                if review && !reading {
                    let cuts = commands.cuts(in: document.text, words: words)
                    Text("\(cuts) cuts").accessibilityLabel("\(cuts) prose \(cuts == 1 ? "suggestion" : "suggestions") to consider cutting")
                }
                Button { showHelp.toggle() } label: { Image(systemName: "questionmark.circle") }
                    .buttonStyle(.plain).accessibilityLabel("Writing shortcuts").accessibilityHint("Shows the keyboard shortcuts for writing")
                    .popover(isPresented: $showHelp) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Keep your hands on the story").font(.headline)
                            Text("⌘B bold · ⌘I italic · ⌘K link · ⇧⌘X strikethrough\n⇧⌘H heading · ⇧⌘8 bullets · ⇧⌘7 numbers · ⇧⌘L scene break · ⌘F find\nReturn continues a list; Tab indents it\nTab / Escape: move past closing markers\nReturn: leave formatting and start a new line\n" + (Edition.isLight ? "⇧⌘F: paragraph focus" : "⇧⌘F: paragraph focus · ⌃⌘S: writing desk"))
                            if !Edition.isLight { Text("Click a file in the writing desk to switch to it; drag files and folders to rearrange them. Use the arrow keys to move through the list, Return to open, ⇧Return to rename, ⌘Delete to trash. Control-click for colors, pins, and more. A two-finger horizontal swipe shows or hides the desk.") }
                            Text("Visual styles, focus dimming, and prose suggestions never change your saved Markdown.").foregroundStyle(.secondary)
                        }.padding(22).frame(width: 370)
                    }
            }.font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 18).padding(.vertical, 12)
            .background(WritingTheme.named(themeName).chromeColor)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Status bar")
        }
    }
}

struct PreferencesView: View {
    @ObservedObject var updater: AppUpdater
    @AppStorage("reviewWords") private var words = Prose.defaultWords
    @AppStorage("fontSize") private var fontSize = 19.0
    @AppStorage("pageWidth") private var pageWidth = 680.0
    @AppStorage("sessionGoal") private var sessionGoal = 500
    @AppStorage("autoSnapshots") private var autoSnapshots = true
    @AppStorage(DeskQuieting.storageKey) private var deskFades = true
    @EnvironmentObject private var browser: FolderBrowser
    @State private var confirmGuide = false
    @State private var guideMessage: String?
    var body: some View {
        TabView {
            Form {
                FileHandlingSettings()
                if Edition.isLight {
                    UpdateSettings(updater: updater)
                    Section("Writing goal") {
                        Stepper("Session goal: \(sessionGoal) words", value: $sessionGoal, in: 0...10000, step: 100)
                        Text("Set the goal to 0 to hide it.").font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Section("Writing desk") {
                        RecentTabToggle()
                        Text("Adds a Recent tab beside the desk's other tabs, listing the files you have open, newest first. It's off until you turn it on, and turning it off forgets the list.")
                            .font(.caption).foregroundStyle(.secondary)
                        Toggle("Fade the desk while I type", isOn: $deskFades)
                        Text("After a few seconds of steady typing, the desk fades almost away where it is, so it stops pulling at your eye and the page never moves. Move the mouse and it comes straight back.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    WritingFolderSettings()
                    UpdateSettings(updater: updater)
                    Section("Revisions") {
                        Toggle("Keep a daily snapshot of my manuscript", isOn: $autoSnapshots)
                        Text("In a Fiction Project, Sable saves a copy of your chapters once a day if anything changed, and keeps the newest 20. Snapshots you save yourself are never removed. Find them under File → Revision History.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Section("Writing goal") {
                        Stepper("Session goal: \(sessionGoal) words", value: $sessionGoal, in: 0...10000, step: 100)
                        Text("Set the goal to 0 to hide it.").font(.caption).foregroundStyle(.secondary)
                    }
                    Section("Goal with a deadline") { WritingGoalSection() }
                    Section("Writing record") { WritingRecordSection() }
                    Section("Sable Guide") {
                        Button("Regenerate Guide…") { regenerateGuide() }
                        if let guideMessage { Text(guideMessage).font(.caption).foregroundStyle(.secondary) }
                        else { Text("Adds a fresh copy of the Markdown guide to your writing folder.").font(.caption).foregroundStyle(.secondary) }
                    }
                    .confirmationDialog("A guide is already in your writing folder.", isPresented: $confirmGuide) {
                        Button("Replace It", role: .destructive) { writeGuide(replacing: true) }
                        Button("Keep Both") { writeGuide(replacing: false) }
                        Button("Cancel", role: .cancel) {}
                    } message: { Text("Replacing it discards any changes you made to that file. Keep Both saves the new copy with a number.") }
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("General", systemImage: "gearshape") }

            Form { WritingStyleControls(showsSceneTags: !Edition.isLight) }
                .formStyle(.grouped)
                .tabItem { Label("Writing", systemImage: "textformat") }

            ScrollView { SentenceOptions(showsNames: !Edition.isLight).frame(maxWidth: .infinity) }
                .tabItem { Label("Highlights", systemImage: "highlighter") }

            Form {
                Section("Words and phrases to consider cutting") {
                    TextEditor(text: $words).font(.body).frame(height: 160)
                        .accessibilityLabel("Words and phrases to consider cutting, separated by commas")
                    Text("Separate entries with commas. These are style suggestions; dialogue and narrative voice may need them.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Restore default words") { words = Prose.defaultWords }
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("Review", systemImage: "scissors") }
        }
        .frame(width: 560, height: 520)
    }

    private var guideFolder: URL {
        browser.writingFolder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Sable Markdown Writer")
    }

    private func regenerateGuide() {
        if Tutorial.guideExists(in: guideFolder) { confirmGuide = true } else { writeGuide(replacing: false) }
    }

    private func writeGuide(replacing: Bool) {
        do {
            let url = try Tutorial.regenerate(in: guideFolder, replacing: replacing)
            guideMessage = "Saved “\(url.lastPathComponent)” in \(guideFolder.lastPathComponent)."
            browser.reload()
        } catch { guideMessage = "Could not write the guide: \(error.localizedDescription)" }
    }
}

/// File → Open Recent Project: the same list as the desk's Recent Projects section.
struct RecentProjectsMenu: View {
    let browser: FolderBrowser
    @AppStorage(RecentProjects.storageKey) private var stored = ""

    var body: some View {
        let projects = RecentProjects.existing(in: stored, isProject: FictionProject.isProject)
        Menu("Open Recent Project") {
            ForEach(projects, id: \.path) { project in
                Button(FictionProject.load(project)?.title ?? project.lastPathComponent) { FictionProjectOpener.show(project, browser: browser) }
            }
            if !projects.isEmpty { Divider() }
            Button("Clear Menu") { stored = "" }.disabled(projects.isEmpty)
        }
    }
}
