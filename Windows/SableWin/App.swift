import CSableWin
import Foundation

/// The open document and what the File menu does with it.
final class App {
    let editor = Editor()
    private var file: TextFile?
    /// The text as last opened or saved.
    private var saved = ""
    private var readOnly = false
    private var showsEdited = false

    private var name: String { file.map { URL(fileURLWithPath: $0.path).lastPathComponent } ?? "Untitled" }

    func showSample() {
        file = nil
        editor.load(sampleText.replacingOccurrences(of: "\n", with: "\r"))
        settle()
    }

    /// Returns a sentence to show when the file can't be opened or can't be edited.
    @discardableResult
    func open(path: String) -> String? {
        let opened: TextFile
        do { opened = try TextFile(path: path) } catch TextFile.Problem.notText {
            return "That file isn't UTF-8 text, so this test can't open it. Nothing was changed."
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
    }

    private func showTitle() {
        withUTF16("\(showsEdited ? "• " : "")\(name)\(readOnly ? " (read only)" : "") · Sable editor test") { title, _ in sable_set_title(title) }
    }

    private var edited: Bool { !readOnly && editor.editorText != saved }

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
        if let message = open(path: path) { alert(message) }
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

    private func alert(_ message: String) { withUTF16(message) { text, _ in sable_alert(text) } }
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
