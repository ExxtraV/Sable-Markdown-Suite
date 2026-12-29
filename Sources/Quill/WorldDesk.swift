import SwiftUI
import AppKit
import Combine

/// Draft or World, at the foot of the writing desk. Only a Fiction Project has the two.
struct WorkspaceSwitch: View {
    let inWorld: Bool
    let choose: (_ world: Bool) -> Void

    var body: some View {
        Picker("Workspace", selection: Binding(get: { inWorld }, set: { choose($0) })) {
            Text("Draft").tag(false)
            Text("World").tag(true)
        }
        .pickerStyle(.segmented).labelsHidden()
        .help("Draft (⌃⌘1) is your chapters. World (⌃⌘2) is your outline, characters, places, and notes.")
        .accessibilityLabel("Workspace")
        .padding(.horizontal, 14).padding(.vertical, 10)
    }
}

/// Reads what World lists off the main thread, reusing the cards whose files haven't changed.
@MainActor
final class WorldList: ObservableObject {
    @Published private(set) var entries: [WorldEntry] = []
    private var cards: [IndexedCard] = []
    private var task: Task<Void, Never>?

    func reload(_ project: URL) {
        let known = cards
        task?.cancel()
        task = Task {
            let (cards, entries) = await Task.detached(priority: .utility) { () -> ([IndexedCard], [WorldEntry]) in
                let cards = CardIndex.load(project: project, reusing: known)
                return (cards, WorldContents.entries(project: project, items: LookUp.items(project: project, cards: cards, files: ProjectSearch.markdownFiles(in: project))))
            }.value
            guard !Task.isCancelled else { return }
            self.cards = cards
            if entries != self.entries { self.entries = entries }
        }
    }
}

/// World's side of the writing desk: everything in the project that isn't a chapter, as plain lists.
struct WorldDesk: View {
    @EnvironmentObject private var browser: FolderBrowser
    @ObservedObject var world: WorldModel
    let project: URL
    /// The file open in Draft, which can't go to the Trash from here.
    let draftURL: URL?
    let open: (_ url: URL, _ atEnd: Bool) -> Void
    let openTimeline: () -> Void
    @StateObject private var list = WorldList()
    @State private var adding: WorldSection?
    @State private var renaming: WorldEntry?
    @State private var name = ""
    @State private var asking = false
    @State private var problem: String?
    private let poll = Timer.publish(every: 3, tolerance: 0.6, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(browser.project?.title ?? project.lastPathComponent).font(.system(size: 14, weight: .semibold)).lineLimit(1).accessibilitySectionHeading()
                Text("World").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(WorldSection.allCases, id: \.self, content: sectionView)
                }
                .padding(.horizontal, 12).padding(.bottom, 16)
            }
            if let problem { Text(problem).font(.caption).foregroundStyle(.orange).padding(.horizontal, 20).padding(.vertical, 8) }
            if let batch = browser.lastTrashed { trashNotice(batch) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("World desk")
        .alert(renaming == nil ? (adding?.addTitle ?? "") : "Rename File", isPresented: $asking) {
            TextField(adding?.item?.prompt ?? "Name", text: $name)
            Button(renaming == nil ? "Add" : "Rename", action: saveName)
            Button("Cancel", role: .cancel) {}
        }
        .onAppear { list.reload(project) }
        .onChange(of: project) { _, project in list.reload(project) }
        // A rename from the File menu, or a move made anywhere else in Sable, shows at once.
        .onChange(of: browser.movesMade) { _, _ in list.reload(project) }
        .whileInUse(poll) { list.reload(project) }
    }

    private func sectionView(_ section: WorldSection) -> some View {
        let entries = list.entries.filter { $0.section == section }
        let key = "world:" + section.rawValue
        let folded = browser.isSectionFolded(key)
        return VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                Button { withQuietAnimation { browser.toggleSection(key) } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: folded ? "chevron.right" : "chevron.down").font(.system(size: 8, weight: .bold)).frame(width: 10)
                        Text(section.title.uppercased()).font(.system(size: 9.5, weight: .semibold)).tracking(1.1).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(section.title).accessibilityValue(folded ? "Collapsed" : "Expanded").accessibilityAddTraits(.isHeader)
                Button { ask(toAdd: section) } label: { Image(systemName: "plus").font(.system(size: 10)).frame(width: 22, height: 20).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help(section.addTitle).accessibilityLabel(section.addTitle)
            }
            .foregroundStyle(.secondary).padding(.horizontal, 8).padding(.vertical, 3)
            if !folded {
                if section == .story { row("Story Timeline", detail: "", icon: "chart.line.uptrend.xyaxis", current: world.onTimeline, action: openTimeline) }
                ForEach(entries) { entry in
                    row(entry.title, detail: entry.detail, icon: nil, current: world.url?.standardizedFileURL.path == entry.url.standardizedFileURL.path) { open(entry.url, false) }
                        .contextMenu { menu(entry) }
                        .accessibilityActions { menu(entry) }
                }
                if entries.isEmpty, section != .story {
                    Text("None yet").font(.system(size: 11)).foregroundStyle(.secondary).padding(.leading, 24).padding(.vertical, 4)
                }
            }
        }
    }

    private func row(_ title: String, detail: String, icon: String?, current: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).font(.system(size: 12, weight: current ? .medium : .regular)).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 4)
                if let icon { Image(systemName: icon).font(.system(size: 10)).foregroundStyle(.secondary).accessibilityHidden(true) }
                if !detail.isEmpty { Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) }
            }
            .padding(.leading, 24).padding(.trailing, 8).padding(.vertical, 5)
            .background(current ? Color.accentColor.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title).accessibilityValue(detail).accessibilityHint("Opens this page")
        .accessibilityAddTraits(current ? .isSelected : [])
    }

    @ViewBuilder private func menu(_ entry: WorldEntry) -> some View {
        Button("Rename File…") {
            adding = nil
            renaming = entry
            name = entry.url.deletingPathExtension().lastPathComponent
            asking = true
        }
        Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) }
        Divider()
        Button("Move to Trash") { trash(entry) }
    }

    private func trashNotice(_ batch: TrashBatch) -> some View {
        HStack(spacing: 8) {
            Text("Moved \(batch.summary) to the Trash").lineLimit(1)
            Spacer(minLength: 0)
            Button("Undo") { attempt { try browser.undoTrash() } }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
                .accessibilityHint("Puts \(batch.summary) back where it was")
        }
        .font(.system(size: 11)).padding(.horizontal, 20).padding(.vertical, 8)
    }

    // MARK: Actions

    private func ask(toAdd section: WorldSection) {
        renaming = nil
        adding = section
        name = ""
        asking = true
    }

    private func attempt(_ action: () throws -> Void) {
        problem = nil
        do { try action() } catch { problem = error.localizedDescription }
        list.reload(project)
    }

    private func saveName() {
        attempt {
            if let entry = renaming {
                try browser.rename(BrowserEntry(url: entry.url, isDirectory: false), to: name)
            } else if let item = adding?.item {
                open(try browser.createProjectItem(item, named: name), false)
            } else if let folderName = adding?.folderName {
                let folder = project.appendingPathComponent(folderName, isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                open(try browser.create(.file, named: name, in: folder), true)
            }
        }
    }

    /// An open page is saved and closed first, so nothing goes on writing to a file in the Trash.
    private func trash(_ entry: WorldEntry) {
        let move = { attempt { try browser.trash(BrowserEntry(url: entry.url, isDirectory: false), protecting: [draftURL].compactMap { $0 }) } }
        guard world.url?.standardizedFileURL.path == entry.url.standardizedFileURL.path else { return move() }
        world.openTimeline { failure in
            if let failure { problem = failure.localizedDescription } else { move() }
        }
    }
}
