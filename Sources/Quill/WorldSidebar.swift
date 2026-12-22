import SwiftUI
import Combine
import QuillCore

/// The writing desk deliberately stays small: one thing at a time. Files and the outline
/// live on separate tabs, so a long file list never buries your headings. A Fiction Project opens on its Manuscript:
/// only the chapters, with the open one's headings beneath it, so cards and notes stay off the desk until they're wanted.
struct WritingSidebar: View {
    /// The open document, compared by revision (see LiveText).
    let text: LiveText
    let commands: EditorCommands
    let chooseFolder: () -> Void
    let currentURL: URL?
    let switchFile: (URL) -> Void
    let showParallel: (URL) -> Void
    var parallelURL: URL? = nil
    var showCard: (URL) -> Void = { _ in }
    var releaseCurrentDocument: () -> Void = {}
    var exportManuscript: () -> Void = {}
    var exportDocument: () -> Void = {}
    var showRevisions: () -> Void = {}
    /// Puts a Fiction Project from anywhere on the desk (the Recent Projects section).
    var openProject: (URL) -> Void = { _ in }
    @EnvironmentObject private var browser: FolderBrowser
    @AppStorage("outlineTitle") private var outlineTitle = "Outline"
    @AppStorage("outlineLevel") private var outlineLevel = 0
    /// The tab outside a Fiction Project, and the one inside. They're apart so a project always starts on its chapters.
    @AppStorage("sidebarTab") private var folderTab = "files"
    @AppStorage("projectDeskTab") private var projectTab = "manuscript"
    @State private var showOutlineOptions = false
    @State private var showViewOptions = false
    @State private var search = ""

    private var chapters: [ChapterHeading] {
        MarkdownSyntax.headings(in: text.text).filter { outlineLevel == 0 || $0.level == outlineLevel }
    }
    private var outlineName: String {
        let trimmed = outlineTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Outline" : trimmed
    }
    private enum Section: String { case files, outline, manuscript, recent }
    @AppStorage(RecentFiles.enabledKey) private var showRecent = false
    /// Manuscript is a tab only inside a Fiction Project; Recent only when it has been turned on.
    private var section: Section {
        if inProject { return projectTab == "files" ? .files : (projectTab == "recent" && showRecent ? .recent : .manuscript) }
        if folderTab == "recent", showRecent { return .recent }
        return folderTab == "outline" ? .outline : .files
    }
    private var inProject: Bool { browser.projectURL != nil }
    private var showingFiles: Bool { section == .files }

    /// Export is always in reach at the bottom of the desk, so it doesn't take a trip to the File menu.
    private var exportBar: some View {
        HStack {
            if browser.projectURL != nil {
                Menu {
                    Button("Export Manuscript…", action: exportManuscript)
                    Button("Export This Document…", action: exportDocument)
                } label: { Label("Export", systemImage: "square.and.arrow.up") }
                    .menuStyle(.borderlessButton).fixedSize()
                    .help("Export the manuscript or this document as PDF, EPUB, Word, or Markdown")
            } else {
                Button(action: exportDocument) { Label("Export…", systemImage: "square.and.arrow.up") }
                    .buttonStyle(.plain).help("Export this document as PDF, EPUB, Word, or Markdown")
            }
            Spacer()
            Button(action: showRevisions) { Label("Revisions", systemImage: "clock.arrow.circlepath") }
                .buttonStyle(.plain).help("Save a snapshot of your draft, see what has changed since, and restore an earlier version")
        }
        .font(.callout).foregroundStyle(.secondary)
        .padding(.horizontal, 14).padding(.vertical, 9)
    }

    private var searchPrompt: String {
        switch section {
        case .files: return "Search “\(browser.current?.lastPathComponent ?? "files")”"
        case .outline: return "Search headings"
        case .manuscript: return "Search chapters"
        case .recent: return "Search recent files"
        }
    }

    /// The tabs this desk has right now. Inside a Fiction Project the Manuscript takes the outline's place, since it shows
    /// the open chapter's headings; Recent is there only when turned on.
    private var tabs: [(section: Section, title: String, icon: String)] {
        var list: [(Section, String, String)] = inProject
            ? [(.manuscript, "Manuscript", "books.vertical"), (.files, "Files", "doc.text")]
            : [(.files, "Files", "doc.text"), (.outline, outlineName, "list.bullet")]
        if showRecent { list.append((.recent, "Recent", "clock")) }
        return list
    }

    private var tabSelection: Binding<String> { Binding(get: { section.rawValue }, set: { if inProject { projectTab = $0 } else { folderTab = $0 } }) }

    /// Names if they fit, then icons alone, then a dropdown, so the tabs never spill past the desk's edge however
    /// narrow it is dragged or however many tabs there are (Files, Outline, Manuscript, Recent).
    private var tabStrip: some View {
        ViewThatFits(in: .horizontal) {
            Picker("Writing desk section", selection: tabSelection) {
                ForEach(tabs, id: \.section) { Text($0.title).lineLimit(1).tag($0.section.rawValue) }
            }.pickerStyle(.segmented).labelsHidden().fixedSize(horizontal: true, vertical: false).frame(maxWidth: .infinity)
            Picker("Writing desk section", selection: tabSelection) {
                ForEach(tabs, id: \.section) { Label($0.title, systemImage: $0.icon).labelStyle(.iconOnly).help($0.title).tag($0.section.rawValue) }
            }.pickerStyle(.segmented).labelsHidden().fixedSize(horizontal: true, vertical: false).frame(maxWidth: .infinity)
            Picker("Writing desk section", selection: tabSelection) {
                ForEach(tabs, id: \.section) { Text($0.title).tag($0.section.rawValue) }
            }.pickerStyle(.menu).labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                tabStrip
                if section != .recent {
                    Button {
                        if showingFiles { showViewOptions.toggle() } else { showOutlineOptions.toggle() }
                    } label: { Image(systemName: "slider.horizontal.3").frame(width: 24, height: 24) }
                        .buttonStyle(.plain).help(showingFiles ? "Sort, layout, and color labels" : (inProject ? "Choose which headings show under the open chapter" : "Name and filter your outline"))
                        .accessibilityLabel(showingFiles ? "File list options" : "Outline options")
                        .accessibilityHint(showingFiles ? "Opens sorting, layout, and color label choices" : "Opens the outline's name and heading filter")
                        .popover(isPresented: $showViewOptions, arrowEdge: .bottom) { SidebarOptions().environmentObject(browser) }
                        .popover(isPresented: $showOutlineOptions, arrowEdge: .bottom) { OutlineControls(names: !inProject) }
                }
            }.padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 10)

            // The Manuscript keeps its search behind a button beside the project's name.
            if section != .manuscript {
                TextField(searchPrompt, text: $search)
                    .textFieldStyle(.roundedBorder).padding(.horizontal, 14).padding(.bottom, 10)
                    .accessibilityLabel("Search the writing desk").accessibilityHint(searchPrompt)
            }

            ScrollViewReader { proxy in
                ScrollView {
                    Group {
                        switch section {
                        case .files:
                            VStack(alignment: .leading, spacing: 0) {
                                FolderBrowserSection(currentURL: currentURL, search: search, chooseFolder: chooseFolder,
                                    switchFile: switchFile, showParallel: showParallel, parallelURL: parallelURL, showCard: showCard,
                                    releaseCurrentDocument: releaseCurrentDocument)
                                if browser.projectURL == nil, search.isEmpty { RecentProjectsSection(open: openProject) }
                            }
                        case .outline: outline
                        case .recent: RecentTab(currentURL: currentURL, search: search, switchFile: switchFile)
                        case .manuscript: ManuscriptTab(currentURL: currentURL, liveText: text, search: $search, switchFile: switchFile, jump: { commands.jump(to: $0) })
                        }
                    }.padding(.horizontal, 12).padding(.bottom, 16)
                }
                .onChange(of: browser.selection) { _, url in if let url { proxy.scrollTo(url) } }
            }
            Divider()
            exportBar
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Writing desk")
        .onChange(of: section) { _, _ in search = "" }
    }

    private var outline: some View {
        VStack(alignment: .leading, spacing: 2) {
            let shown = chapters.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }
            if chapters.isEmpty {
                Text(outlineLevel == 0 ? "Add # headings to build your outline." : "No level \(outlineLevel) headings yet.")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
            } else if shown.isEmpty {
                Text("No headings match.").font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
            }
            ForEach(shown) { heading in
                Button { commands.jump(to: heading.range) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(heading.title).font(.system(size: heading.level == 1 ? 13 : 12, weight: heading.level == 1 ? .medium : .regular)).lineLimit(2)
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, CGFloat(min(heading.level - 1, 3)) * 12)
                    .padding(.vertical, 5).padding(.horizontal, 6)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityLabel(heading.title)
                    .accessibilityValue("Heading level \(heading.level)")
                    .accessibilityHint("Jumps to this heading in your writing")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(outlineName)
    }
}

/// How the file list looks and sorts, plus the words you give each color.
struct SidebarOptions: View {
    @EnvironmentObject private var browser: FolderBrowser
    @AppStorage("sidebarCompact") private var compact = false
    @AppStorage("sidebarShowIcons") private var showIcons = true
    @AppStorage("sidebarShowExtensions") private var showExtensions = false
    @AppStorage("sidebarShowModified") private var showModified = false
    @AppStorage("sidebarShowWords") private var showWords = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("File list").font(.headline).accessibilitySectionHeading()
            VStack(alignment: .leading, spacing: 8) {
                Text("Sort by").font(.caption).foregroundStyle(.secondary)
                Picker("Sort by", selection: $browser.sort) {
                    ForEach(FileSort.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
                Toggle("Folders first", isOn: $browser.foldersFirst)
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text("Show").font(.caption).foregroundStyle(.secondary)
                Toggle("Icons", isOn: $showIcons)
                Toggle("File extensions", isOn: $showExtensions)
                Toggle("Last modified", isOn: $showModified)
                Toggle("Word count", isOn: $showWords)
                Toggle("Compact rows", isOn: $compact)
                RecentTabToggle()
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text("Color labels").font(.caption).foregroundStyle(.secondary)
                ForEach(MarkColor.allCases, id: \.self) { color in
                    HStack(spacing: 8) {
                        Circle().fill(color.color).frame(width: 10, height: 10).accessibilityHidden(true)
                        TextField(color.name, text: Binding(get: { browser.colorLabels[color] ?? "" }, set: { browser.setLabel($0, for: color) }))
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("What \(color.name) means")
                    }
                }
                Text("Name what each color means to you, like Draft or Revised.").font(.caption).foregroundStyle(.secondary)
            }
            Button("Reset Layout") {
                compact = false; showIcons = true; showExtensions = false; showModified = false; showWords = false
                browser.sort = .name; browser.foldersFirst = true
            }.controlSize(.small)
        }
        .toggleStyle(.checkbox)
        .padding(18).frame(width: 270)
    }
}

// MARK: - Manuscript overview

/// Reads chapter word counts off the main thread, reusing the counts of files that haven't changed.
@MainActor
final class ManuscriptModel: ObservableObject {
    @Published private(set) var chapters: [ChapterStat] = []
    private var task: Task<Void, Never>?

    func reload(folder: URL, order: [String]?) {
        let previous = chapters
        task?.cancel()
        task = Task {
            let loaded = await Task.detached(priority: .utility) { ManuscriptStats.load(folder: folder, order: order, reusing: previous) }.value
            guard !Task.isCancelled, loaded != chapters else { return }
            chapters = loaded
        }
    }

    /// Shows a new order immediately, before the next reload confirms it.
    func apply(order names: [String]) {
        let byPath = Dictionary(chapters.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        chapters = names.compactMap { byPath[$0] }
    }
}

/// The manuscript and nothing else: the project's name, its words, and every chapter in reading order, with the open
/// chapter's headings beneath it. Chapters can be dragged into a new order, which is saved in the project without
/// touching the files.
private struct ManuscriptTab: View {
    @EnvironmentObject private var browser: FolderBrowser
    let currentURL: URL?
    let liveText: LiveText
    @Binding var search: String
    let switchFile: (URL) -> Void
    let jump: (NSRange) -> Void
    @StateObject private var model = ManuscriptModel()
    @AppStorage("outlineLevel") private var outlineLevel = 0
    @State private var searching = false
    @State private var showGoal = false
    @State private var goalText = ""
    @State private var targetedID: URL?
    @State private var problem: String?
    @FocusState private var focusedChapter: URL?
    @FocusState private var searchFocused: Bool
    private let poll = Timer.publish(every: 3, tolerance: 0.6, on: .main, in: .common).autoconnect()

    private func isCurrent(_ chapter: ChapterStat) -> Bool { chapter.url.standardizedFileURL.path == currentURL?.standardizedFileURL.path }
    private func words(_ chapter: ChapterStat) -> Int {
        // The chapter you're typing in counts live; the rest come from disk.
        isCurrent(chapter) ? ManuscriptStats.wordCount(in: liveText.text) : chapter.words
    }
    private func label(_ chapter: ChapterStat, number: Int) -> String {
        ManuscriptStats.label(heading: isCurrent(chapter) ? ManuscriptStats.heading(in: liveText.text) : chapter.heading, fileTitle: chapter.title, position: number)
    }
    private var total: Int { model.chapters.reduce(0) { $0 + words($1) } }
    private var goal: Int? { browser.project?.wordGoal }
    private var paths: [String] { model.chapters.map(\.path) }
    /// A file of the project that's open but isn't a chapter: a card, an outline, a note.
    private var openElsewhere: URL? {
        guard let currentURL, browser.isInProject(currentURL), browser.chapterPath(of: currentURL) == nil else { return nil }
        return currentURL
    }

    /// A chapter with its place in the manuscript and the name it shows.
    private struct Row: Identifiable {
        let chapter: ChapterStat
        let number: Int
        let label: String
        /// The folder to name above this row, when it is the first one from that folder.
        let folder: String?
        var id: URL { chapter.id }
    }
    private var rows: [Row] {
        var last = ""
        return model.chapters.enumerated().compactMap { index, chapter in
            let name = label(chapter, number: index + 1)
            guard search.isEmpty || name.localizedCaseInsensitiveContains(search) || chapter.title.localizedCaseInsensitiveContains(search) else { return nil }
            defer { last = chapter.folder }
            return Row(chapter: chapter, number: index + 1, label: name, folder: chapter.folder != last && !chapter.folder.isEmpty ? chapter.folder : nil)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if searching {
                TextField("Search chapters", text: $search).textFieldStyle(.roundedBorder).focused($searchFocused)
                    .onExitCommand(perform: endSearch).accessibilityLabel("Search chapters")
            }
            if let openElsewhere { openFile(openElsewhere) }
            let shown = rows
            if model.chapters.isEmpty {
                Text("No chapters yet. Add one and it will appear here, ready to arrange.").font(.caption).foregroundStyle(.secondary).padding(.horizontal, 8)
            } else if shown.isEmpty {
                Text("No chapters match.").font(.caption).foregroundStyle(.secondary).padding(.horizontal, 8)
            }
            VStack(alignment: .leading, spacing: 1) {
                ForEach(shown) { row in
                    if let folder = row.folder { folderHeading(folder) }
                    chapterRow(row, among: shown)
                    if isCurrent(row.chapter) { headings(under: row.chapter.folder.isEmpty ? 38 : 48) }
                }
                Button(action: newChapter) {
                    HStack(spacing: 8) {
                        Image(systemName: "plus").font(.system(size: 10)).frame(width: 22, alignment: .trailing)
                        Text("New Chapter").font(.system(size: 12))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.secondary).padding(.vertical, 6).padding(.horizontal, 8).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Adds a chapter beside the one that's open")
            }
            if let problem { Text(problem).font(.caption).foregroundStyle(.orange) }
        }
        .onAppear(perform: reload)
        .whileInUse(poll) { reload() }
        .onChange(of: browser.project?.chapterOrder) { _, _ in reload() }
        .onChange(of: browser.manuscriptURL) { _, _ in endSearch(); reload() }
        .onChange(of: currentURL) { _, _ in reload() }
    }

    private func reload() {
        guard let folder = browser.manuscriptURL else { return }
        model.reload(folder: folder, order: browser.project?.chapterOrder)
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(browser.project?.title ?? "Manuscript").font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    .accessibilitySectionHeading()
                Spacer(minLength: 0)
                Button { if searching { endSearch() } else { searching = true; searchFocused = true } } label: {
                    Image(systemName: "magnifyingglass").frame(width: 22, height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(.secondary).help("Search chapters")
                .accessibilityLabel(searching ? "Close chapter search" : "Search chapters")
                Menu {
                    Button(goal == nil ? "Set Word Goal…" : "Change Word Goal…", action: editGoal)
                    if let projectURL = browser.projectURL {
                        Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([projectURL]) }
                    }
                    if browser.canLeaveProject { Divider(); Button("Leave Project") { browser.leaveProject() } }
                    // A project outside the writing folder has nothing above it to leave to, only the way back.
                    if browser.visiting != nil, let writing = browser.writingFolder {
                        Divider()
                        Button("Back to \(writing.lastPathComponent)") { browser.endVisit() }
                    }
                } label: { Image(systemName: "ellipsis").frame(width: 22, height: 22) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Project options")
            }
            Button(action: editGoal) { Text(progress).font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary) }
                .buttonStyle(.plain).help(goal == nil ? "Set a word goal" : "Change the word goal")
                .accessibilityLabel("Manuscript words").accessibilityValue(progress).accessibilityHint("Sets a word goal")
                .popover(isPresented: $showGoal, arrowEdge: .bottom) { goalEditor }
        }
        .padding(.horizontal, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Manuscript summary")
    }

    private var progress: String {
        guard let goal else { return "\(total.formatted()) \(total == 1 ? "word" : "words")" }
        return "\(total.formatted()) of \(goal.formatted()) words"
    }
    private func editGoal() { goalText = goal.map(String.init) ?? ""; showGoal = true }
    private func endSearch() { search = ""; searching = false }

    private var goalEditor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Manuscript goal").font(.headline)
            TextField("Words", text: $goalText).textFieldStyle(.roundedBorder).onSubmit(saveGoal)
            HStack {
                ForEach([50_000, 80_000, 100_000], id: \.self) { preset in
                    Button(preset.formatted()) { goalText = String(preset) }.controlSize(.small)
                }
            }
            HStack {
                if goal != nil { Button("Remove Goal") { setGoal(nil) } }
                Spacer()
                Button("Save", action: saveGoal).keyboardShortcut(.defaultAction)
            }
            Text("The goal is saved with the project, so it goes wherever the project goes.").font(.caption).foregroundStyle(.secondary)
        }.padding(18).frame(width: 290)
    }

    private func saveGoal() { setGoal(Int(goalText.filter(\.isNumber))) }
    private func setGoal(_ value: Int?) {
        do { try browser.setWordGoal(value); showGoal = false } catch { problem = error.localizedDescription }
    }

    // MARK: The open file's headings

    /// An open file that isn't a chapter gets a line of its own, so the desk always says where you are.
    private func openFile(_ url: URL) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 8) {
                Image(systemName: "doc.text").font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 22, alignment: .trailing)
                Text(url.deletingPathExtension().lastPathComponent).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 6).padding(.horizontal, 8)
            .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(url.deletingPathExtension().lastPathComponent), open now, not a chapter")
            headings(under: 38)
        }
    }

    /// The open file's headings, indented by level. Its opening title is left out: the row above already says it.
    private func headings(under inset: CGFloat) -> some View {
        let title = ManuscriptStats.heading(in: liveText.text)
        let all = MarkdownSyntax.headings(in: liveText.text)
        let inside = title != nil && all.first?.level == 1 ? Array(all.dropFirst()) : all
        let shown = inside.filter { outlineLevel == 0 || $0.level == outlineLevel }
        let top = shown.map(\.level).min() ?? 1
        return ForEach(shown) { heading in
            Button { jump(heading.range) } label: {
                Text(heading.title).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, inset + CGFloat(min(heading.level - top, 3)) * 10)
                    .padding(.vertical, 4).padding(.trailing, 8).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(heading.title).accessibilityValue("Heading level \(heading.level)")
            .accessibilityHint("Jumps to this heading in your writing")
        }
    }

    // MARK: Chapters

    /// The name of a folder inside Manuscript, above its chapters. Its menu moves the folder and everything in it.
    private func folderHeading(_ folder: String) -> some View {
        let beside = ManuscriptStats.siblings(of: folder, in: paths)
        let index = beside.firstIndex(of: folder) ?? 0
        return Text(folder.replacingOccurrences(of: "/", with: " › ")).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 10).padding(.bottom, 3).padding(.horizontal, 8).contentShape(Rectangle())
            .accessibilitySectionHeading()
            .accessibilityAction(named: "Move up") { move(folder, to: index - 1, name: folder, spoken: true) }
            .accessibilityAction(named: "Move down") { move(folder, to: index + 1, name: folder, spoken: true) }
            .contextMenu {
                Button("Move Up") { move(folder, to: index - 1, name: folder) }.disabled(index == 0)
                Button("Move Down") { move(folder, to: index + 1, name: folder) }.disabled(index >= beside.count - 1)
            }
    }

    private func chapterRow(_ row: Row, among shown: [Row]) -> some View {
        let chapter = row.chapter, count = words(chapter), current = isCurrent(chapter)
        // A tap rather than a Button, so the whole row starts a drag: a Button keeps the mouse-down to itself.
        let content = HStack(spacing: 8) {
            Text("\(row.number)").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary).frame(width: 22, alignment: .trailing)
            Text(row.label).font(.system(size: 12, weight: current ? .medium : .regular)).lineLimit(1)
            Spacer(minLength: 4)
            Text(count.formatted()).font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(.leading, chapter.folder.isEmpty ? 0 : 10)
        .padding(.vertical, 6).padding(.horizontal, 8).contentShape(Rectangle())
        .onTapGesture { switchFile(chapter.url) }
        return arrange(describe(content, row, among: shown, count: count, isCurrent: current), row, isCurrent: current)
    }

    /// The chapters and folders in the same folder as this one, and its place among them.
    private func place(of chapter: ChapterStat) -> (index: Int, count: Int) {
        let beside = ManuscriptStats.siblings(of: chapter.path, in: paths)
        return (beside.firstIndex(of: chapter.path) ?? 0, beside.count)
    }
    private func shift(_ row: Row, by step: Int, spoken: Bool = false) {
        move(row.chapter.path, to: place(of: row.chapter).index + step, name: row.label, spoken: spoken)
    }

    /// One element per chapter: "Chapter 3: Title, 1,204 words", with every way of moving it as an action. The row takes
    /// the keyboard too: Return opens it, ↑ and ↓ move between chapters, ⌥↑ and ⌥↓ move the chapter itself.
    private func describe<Content: View>(_ content: Content, _ row: Row, among shown: [Row], count: Int, isCurrent: Bool) -> some View {
        let chapter = row.chapter
        let wordsText = "\(count.formatted()) " + (count == 1 ? "word" : "words")
        let spoken = wordsText + ", position \(row.number) of \(model.chapters.count)" + (isCurrent ? ", open now" : "")
        return content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Chapter \(row.number): \(row.label)")
            .accessibilityValue(spoken)
            .accessibilityHint("Opens this chapter. Custom actions move it.")
            .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { switchFile(chapter.url) }
            .accessibilityAction(named: "Move up") { shift(row, by: -1, spoken: true) }
            .accessibilityAction(named: "Move down") { shift(row, by: 1, spoken: true) }
            .accessibilityAction(named: "Move to top") { move(chapter.path, to: 0, name: row.label, spoken: true) }
            .accessibilityAction(named: "Move to end") { move(chapter.path, to: .max, name: row.label, spoken: true) }
            .focusable().focused($focusedChapter, equals: chapter.url).focusEffectDisabled()
            .onKeyPress(phases: .down) { press in chapterKey(press, row: row, among: shown) }
    }

    /// Dragging, dropping, the menu, and how the row looks while one of them is under way.
    private func arrange<Content: View>(_ content: Content, _ row: Row, isCurrent: Bool) -> some View {
        let chapter = row.chapter
        let fill: Color = targetedID == chapter.id ? Color.accentColor.opacity(0.22) : (isCurrent ? Color.accentColor.opacity(0.14) : .clear)
        return content
            .background(fill, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor, lineWidth: focusedChapter == chapter.url ? 2 : 0))
            .draggable(chapter.url)
            .dropDestination(for: URL.self) { urls, _ in reorder(urls, onto: chapter) } isTargeted: { on in
                if on { targetedID = chapter.id } else if targetedID == chapter.id { targetedID = nil }
            }
            .help("\(chapter.name). Drag to rearrange; your files aren’t renamed or moved.")
            .contextMenu { chapterMenu(row) }
    }

    @ViewBuilder private func chapterMenu(_ row: Row) -> some View {
        let place = place(of: row.chapter)
        Button("Move Up") { shift(row, by: -1) }.disabled(place.index == 0)
        Button("Move Down") { shift(row, by: 1) }.disabled(place.index >= place.count - 1)
        Button("Move to Top") { move(row.chapter.path, to: 0, name: row.label) }.disabled(place.index == 0)
        Button("Move to End") { move(row.chapter.path, to: .max, name: row.label) }.disabled(place.index >= place.count - 1)
        Divider()
        Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([row.chapter.url]) }
    }

    private func chapterKey(_ press: KeyPress, row: Row, among shown: [Row]) -> KeyPress.Result {
        guard let position = shown.firstIndex(where: { $0.id == row.id }) else { return .ignored }
        switch press.key {
        case .return, .space:
            switchFile(row.chapter.url)
        case .upArrow where press.modifiers.contains(.option):
            shift(row, by: -1, spoken: true)
        case .downArrow where press.modifiers.contains(.option):
            shift(row, by: 1, spoken: true)
        case .upArrow:
            guard position > 0 else { return .handled }
            focusedChapter = shown[position - 1].id
        case .downArrow:
            guard position + 1 < shown.count else { return .handled }
            focusedChapter = shown[position + 1].id
        default:
            return .ignored
        }
        return .handled
    }

    /// A chapter is dropped among the chapters of its own folder. Dropping it into another would mean moving the file,
    /// which is the Files tab's job.
    private func reorder(_ urls: [URL], onto target: ChapterStat) -> Bool {
        guard let dropped = urls.first, let path = browser.chapterPath(of: dropped), let chapter = model.chapters.first(where: { $0.path == path }),
              chapter.folder == target.folder else { return false }
        commit(ManuscriptStats.moving(path, to: place(of: target).index, in: paths))
        return true
    }

    private func move(_ path: String, to index: Int, name: String, spoken: Bool = false) {
        let order = ManuscriptStats.moving(path, to: index, in: paths)
        commit(order)
        let beside = ManuscriptStats.siblings(of: path, in: order)
        if spoken, let place = beside.firstIndex(of: path) { Announce.say("\(name) moved to position \(place + 1) of \(beside.count)") }
    }

    private func commit(_ order: [String]) {
        guard order != paths else { return }
        problem = nil
        do {
            try browser.setChapterOrder(order)
            withAnimation(.smooth(duration: 0.2)) { model.apply(order: order) }
            browser.reload()
        } catch { problem = "Couldn’t save the new order: \(error.localizedDescription)" }
    }

    /// The new chapter goes in the same folder as the open one, so writing Act Two adds to Act Two.
    private func newChapter() {
        do {
            let beside = currentURL.flatMap { browser.isChapter($0) ? $0.deletingLastPathComponent() : nil }
            let url = try browser.createProjectItem(.chapter, named: FictionProject.nextChapterName(in: browser.projectURL ?? URL(fileURLWithPath: "/")), in: beside)
            reload()
            switchFile(url)
        } catch { problem = error.localizedDescription }
    }
}

/// The optional Recent tab: files you have had open, newest first. Off until you turn it on, and turning it off forgets the list.
struct RecentTab: View {
    let currentURL: URL?
    let search: String
    let switchFile: (URL) -> Void
    @AppStorage(RecentFiles.storageKey) private var stored = ""

    private var files: [URL] {
        RecentFiles.existing(in: stored).filter { search.isEmpty || $0.deletingPathExtension().lastPathComponent.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if files.isEmpty {
                Text(search.isEmpty ? "Files you open appear here, newest first." : "No recent files match.")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
            }
            ForEach(files, id: \.self) { url in
                let name = url.deletingPathExtension().lastPathComponent, folder = url.deletingLastPathComponent().lastPathComponent
                let isCurrent = currentURL?.standardizedFileURL == url.standardizedFileURL
                Button { switchFile(url) } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name).font(.system(size: 13, weight: isCurrent ? .medium : .regular)).lineLimit(1)
                        Text(folder).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                    }
                    .padding(.vertical, 4).padding(.horizontal, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(isCurrent ? Color.primary.opacity(0.07) : .clear, in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(url.path)
                .accessibilityLabel("\(name), in \(folder)")
                .accessibilityHint("Opens this file")
                .accessibilityAddTraits(isCurrent ? .isSelected : [])
            }
            if !stored.isEmpty {
                Button("Clear Recent Files") { stored = "" }
                    .buttonStyle(.plain).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 6).padding(.top, 8)
            }
        }
    }
}

/// One switch for the Recent tab, in the desk's options and in Settings. Off by default; turning it off forgets the list.
struct RecentTabToggle: View {
    @AppStorage(RecentFiles.enabledKey) private var enabled = false
    @AppStorage(RecentFiles.storageKey) private var stored = ""

    var body: some View {
        Toggle("Recent tab", isOn: Binding(get: { enabled }, set: { enabled = $0; if !$0 { stored = "" } }))
            .help("Adds a Recent tab to the writing desk with the files you have open. Turning it off forgets the list.")
    }
}

/// Fiction Projects opened lately, wherever they live, under the desk's own list. One quiet line until it is
/// opened; nothing at all when there are none, or inside a project.
struct RecentProjectsSection: View {
    let open: (URL) -> Void
    @AppStorage(RecentProjects.storageKey) private var stored = ""
    @AppStorage(RecentProjects.expandedKey) private var expanded = false

    var body: some View {
        let projects = RecentProjects.existing(in: stored, isProject: FictionProject.isProject)
        if !projects.isEmpty {
            VStack(alignment: .leading, spacing: 1) {
                Button { withQuietAnimation { expanded.toggle() } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.system(size: 8, weight: .bold)).frame(width: 10)
                        Text("RECENT PROJECTS").lineLimit(1)
                        Text("\(projects.count)").foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 9.5, weight: .semibold)).tracking(1.1).foregroundStyle(.secondary)
                    .padding(.horizontal, 8).padding(.vertical, 5).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Recent projects")
                .accessibilityValue("\(projects.count) \(projects.count == 1 ? "project" : "projects"), \(expanded ? "expanded" : "collapsed")")
                .accessibilityHint(expanded ? "Collapses the list" : "Expands the list")
                .accessibilityAddTraits(.isHeader)
                if expanded {
                    ForEach(projects, id: \.path) { project in
                        Button { open(project) } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "books.vertical").font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 16).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(FictionProject.load(project)?.title ?? project.lastPathComponent).font(.callout).lineLimit(1).truncationMode(.middle)
                                    Text(RecentProjectsSection.place(of: project)).font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 3).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(project.path)
                        .accessibilityLabel("Open \(project.lastPathComponent)")
                        .accessibilityValue("In \(RecentProjectsSection.place(of: project))")
                        .contextMenu {
                            Button("Open") { open(project) }
                            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([project]) }
                            Divider()
                            Button("Remove from Recent Projects") { stored = RecentProjects.removing(project, from: stored) }
                        }
                        .accessibilityAction(named: "Remove from Recent Projects") { stored = RecentProjects.removing(project, from: stored) }
                    }
                }
            }
            .padding(.top, 8)
        }
    }

    /// Where a project is, said the way Finder would: "~/Documents/Novels".
    static func place(of project: URL) -> String {
        (project.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
    }
}
