import CSableWin
import Foundation
import QuillCore

/// The open document and what the File menu does with it.
final class App {
    let editor = Editor()
    let reader = Reader()
    let settingsWindow = SettingsWindow()
    private(set) var reading = false
    var settings = Settings()
    private var file: TextFile?
    private var matches: [NSRange] = []
    /// The text as last opened or saved.
    private var saved = ""
    private var readOnly = false
    private var showsEdited = false

    private var name: String { file.map { URL(fileURLWithPath: $0.path).lastPathComponent } ?? "Untitled" }

    /// The sample page, dressed for one of the checks' pictures.
    func showSample(as scene: String) {
        show(sampleText)
        switch scene {
        case "theme", "typeface", "writing", "toolbar":
            change { $0.tools = Tool.writers; $0.toolbarHides = false }
            settingsWindow.show(SettingsWindow.Tab.allCases.first { $0.title.lowercased() == scene }!, settings)
        case "arcane", "starfall", "cosmic":
            change { $0.theme = scene; $0.edgeStrength = scene == "arcane" ? 160 : 65 }
        case "focus":
            change { $0.focus = true }
            let place = Int32((sampleText as NSString).range(of: "bookkeeper").location)
            sable_select(place, place)
        case "light":
            change { $0.theme = "parchment"; $0.tools = Tool.all.map(\.id); $0.toolbarHides = false }
        case "reading":
            toggleFullScreen()
            toggleReading()
        default: break
        }
    }
    func startEmpty() { show("") }

    private func show(_ text: String) {
        file = nil
        editor.load(text.replacingOccurrences(of: "\n", with: "\r"))
        settle()
    }

    /// Returns a sentence to show when the file can't be opened or can't be edited.
    @discardableResult
    func open(path: String) -> String? {
        let opened: TextFile
        do { opened = try TextFile(path: path) } catch TextFile.Problem.notText {
            return "That file isn't UTF-8 text, so Sable can't open it. Nothing was changed."
        } catch { return "That file couldn't be read. Nothing was changed." }
        file = opened
        editor.load(opened.editorText)
        settle()
        guard !opened.survives(asShown: saved) else { return nil }
        readOnly = true
        sable_set_read_only(1)
        showTitle()
        return "This file can't be written back exactly as it is, perhaps because it mixes line endings, so it's open for reading only."
    }

    private func settle() {
        saved = editor.editorText
        readOnly = false
        sable_set_read_only(0)
        showsEdited = false
        showTitle()
        if reading { reader.refresh(saved) }
    }

    private func showTitle() {
        withUTF16("\(showsEdited ? "• " : "")\(name)\(readOnly ? " (read only)" : "") · Sable Lightweight") { title, _ in sable_set_title(title) }
    }

    var canWrite: Bool { !readOnly && !reading }
    var edited: Bool { !readOnly && editor.editorText != saved }

    func changed() {
        guard editor.textChanged(), !showsEdited, !readOnly else { return }
        showsEdited = true
        showTitle()
    }

    enum SaveResult: Equatable { case saved, changedOnDisk, failed(UInt32) }

    func save(to path: String, overwriting: Bool) -> SaveResult {
        let text = editor.editorText
        var target = file ?? TextFile.empty
        if target.path != path { target.path = path } else if !overwriting, target.changedOnDisk { return .changedOnDisk }
        let bytes = target.encoded(text)
        let error = withUTF16(path) { path, _ in
            bytes.withUnsafeBytes { sable_write_file(path, $0.bindMemory(to: UInt8.self).baseAddress, UInt32($0.count)) }
        }
        guard error == 0 else { return .failed(error) }
        target.bytes = bytes
        file = target
        saved = text
        showsEdited = false
        showTitle()
        return .saved
    }

    // MARK: Menu

    func chooseAndOpen() {
        guard mayDiscard(), let path = choose(saving: false) else { return }
        openAndRemember(path)
    }

    func openAndRemember(_ path: String) {
        let message = open(path: path)
        if file?.path == path { settings.remember(path) } else { settings.forget(path) }
        Commands.showRecent(settings.recent)
        if let message { alert(message) }
    }

    func openRecent(_ index: Int) {
        guard settings.recent.indices.contains(index), mayDiscard() else { return }
        openAndRemember(settings.recent[index])
    }

    func new() {
        guard mayDiscard() else { return }
        if reading { toggleReading() }
        startEmpty()
    }

    /// Another program may have changed the file while this window was in the background. With nothing unsaved here, the
    /// new version simply appears; otherwise saving asks first.
    func cameToFront() {
        guard let file, !edited, file.changedOnDisk else { return }
        var start: Int32 = 0, end: Int32 = 0
        sable_get_selection(&start, &end)
        open(path: file.path)
        let length = sable_text_length()
        sable_select(min(start, length), min(end, length))
    }

    // MARK: Look

    func applyLook() {
        Editor.theme = ThemePalette.named(settings.theme)
        Editor.bodySize = Float(settings.size)
        Editor.lineSpacing = Float(settings.spacing) / 100
        Editor.dimsMarkers = settings.dimMarkers
        Editor.fadesGradually = settings.fadeGradually
        withLook { look in var look = look; sable_set_look(&look) }
        Backdrop.show(settings)
        if editor.focusing != settings.focus { editor.focusing = settings.focus } else { editor.restyleAll() }
        if reading { reader.refresh(editor.editorText) }
        Tool.show(settings)
        Commands.check(settings)
    }

    func withLook<Result>(_ body: (SableLook) -> Result) -> Result {
        withUTF16(settings.font) { font, _ in
            withUTF16("Consolas") { mono, _ in
                body(SableLook(paper: Editor.paper, ink: Editor.ink, dark: Editor.theme.dark ? 1 : 0, body_font: font, mono_font: mono))
            }
        }
    }

    func change(_ body: (inout Settings) -> Void) {
        let old = settings
        settings.zoom = Int(sable_zoom())
        body(&settings)
        sable_set_zoom(Int32(settings.zoom))
        applyLook()
        settingsWindow.update(settings, from: old)
        settings.save()
    }

    func chooseFont() {
        var name = Array(settings.font.utf16) + [0]
        name += [UInt16](repeating: 0, count: 32 - min(32, name.count))
        guard sable_choose_font(&name) != 0 else { return }
        let chosen = String(decoding: name.prefix { $0 != 0 }, as: UTF16.self)
        if !chosen.isEmpty { change { $0.font = chosen } }
    }

    // MARK: Reading and full screen

    func toggleReading() {
        reading.toggle()
        if reading { reader.open(editor.editorText) } else { reader.close() }
        Commands.showReading(reading)
        if sable_find_shown() != 0 { withUTF16("") { text, _ in sable_set_find_note(text) } }
    }

    /// Nonzero when there is a link at that place on the reading page.
    func link(at position: Int, open: Bool) -> Bool {
        guard let address = reader.link(at: position) else { return false }
        if open { withUTF16(address) { address, _ in sable_open_link(address) } }
        return true
    }

    func toggleFullScreen() {
        sable_set_full_screen(sable_full_screen() == 0 ? 1 : 0)
        Tool.show(settings)
        sable_check_item(Commands.Command.fullScreen.rawValue, sable_full_screen())
    }

    /// Escape steps out of one thing at a time.
    func escape() {
        if sable_find_shown() != 0 { find(SABLE_FIND_CLOSE) }
        else if reading { toggleReading() }
        else if sable_full_screen() != 0 { toggleFullScreen() }
    }

    // MARK: Find

    func find(_ action: Int32) {
        if action == SABLE_FIND_CLOSE { sable_show_find(0); return }
        var buffer = [UInt16](repeating: 0, count: 1024)
        let count = Int(sable_find_text(&buffer, Int32(buffer.count)))
        let query = String(decoding: buffer.prefix(count), as: UTF16.self)
        matches = reading ? Editor.matches(of: query, in: reader.units) : editor.matches(of: query)
        guard !matches.isEmpty else {
            withUTF16(query.isEmpty ? "" : "Not found") { text, _ in sable_set_find_note(text) }
            return
        }
        var start: Int32 = 0, end: Int32 = 0
        if reading { sable_page_selection(&start, &end) } else { sable_get_selection(&start, &end) }
        let index: Int
        switch action {
        case SABLE_FIND_PREVIOUS: index = matches.lastIndex { $0.location < Int(start) } ?? matches.count - 1
        case SABLE_FIND_NEXT: index = matches.firstIndex { $0.location >= Int(start == end ? start : start + 1) } ?? 0
        default: index = matches.firstIndex { $0.location >= Int(start) } ?? 0
        }
        let place = matches[index]
        if reading { sable_page_select(Int32(place.location), Int32(NSMaxRange(place))) } else { sable_select(Int32(place.location), Int32(NSMaxRange(place))) }
        withUTF16("\(index + 1) of \(matches.count)") { text, _ in sable_set_find_note(text) }
    }

    // MARK: Closing

    /// Nonzero when the window may close. What it looked like is remembered for next time.
    func close() -> Bool {
        guard mayDiscard() else { return false }
        var place = [Int32](repeating: 0, count: 5)
        sable_get_place(&place)
        settings.window = place
        settings.zoom = Int(sable_zoom())
        settings.save()
        return true
    }

    @discardableResult
    func save(as newFile: Bool) -> Bool {
        guard !readOnly else { alert("This file is open for reading only."); return false }
        guard let path = newFile ? choose(saving: true) : file?.path ?? choose(saving: true) else { return false }
        var result = save(to: path, overwriting: false)
        if result == .changedOnDisk {
            guard ask("\(name) was changed by something else since you opened it. Replace that version with yours?") == 1 else { return false }
            result = save(to: path, overwriting: true)
        }
        if case let .failed(code) = result {
            alert("The file couldn't be saved (Windows error \(code)). Your writing is still in this window.")
            return false
        }
        settings.remember(path)
        settings.save()
        Commands.showRecent(settings.recent)
        return true
    }

    func mayDiscard() -> Bool {
        guard edited else { return true }
        switch ask("Save your changes to \(name)?", cancel: true) {
        case 1: return save(as: false)
        case 0: return true
        default: return false
        }
    }

    func alert(_ message: String) { withUTF16(message) { text, _ in sable_alert(text) } }
    private func ask(_ message: String, cancel: Bool = false) -> Int32 { withUTF16(message) { text, _ in sable_ask(text, cancel ? 1 : 0) } }
    private func choose(saving: Bool) -> String? {
        var buffer = [UInt16](repeating: 0, count: 32768)
        guard sable_choose_file(saving ? 1 : 0, &buffer, Int32(buffer.count)) != 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }, as: UTF16.self)
    }
}

extension TextFile {
    static var empty: TextFile { try! TextFile(path: "", bytes: Data()) }
}
