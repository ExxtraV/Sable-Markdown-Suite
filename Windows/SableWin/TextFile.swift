import Foundation

/// A Markdown file as it was on disk, and how to write it back the same way: its line endings and byte-order mark.
struct TextFile {
    enum Problem: Error { case notText }
    static let mark: [UInt8] = [0xEF, 0xBB, 0xBF]

    var path: String
    /// The bytes last read or written, to notice when something else has changed the file since.
    var bytes: Data
    var hasMark: Bool
    var newline: String

    /// The file's text with "\r" between lines, the way the editor holds it.
    private(set) var editorText: String

    init(path: String) throws {
        try self.init(path: path, bytes: Data(contentsOf: URL(fileURLWithPath: path)))
    }

    init(path: String, bytes: Data) throws {
        self.path = path
        self.bytes = bytes
        hasMark = bytes.starts(with: Self.mark)
        guard let text = String(bytes: hasMark ? bytes.dropFirst(3) : bytes[...], encoding: .utf8) else { throw Problem.notText }
        newline = text.utf8.contains(10) ? (text.contains("\r\n") ? "\r\n" : "\n") : "\r\n"
        editorText = text.replacingOccurrences(of: "\r\n", with: "\r").replacingOccurrences(of: "\n", with: "\r")
    }

    /// `editorText` as this file's bytes.
    func encoded(_ editorText: String) -> Data {
        Data(hasMark ? Self.mark : []) + Data(editorText.replacingOccurrences(of: "\r", with: newline).utf8)
    }

    /// False when writing the editor's text back wouldn't give the same file, as with mixed line endings or characters
    /// the editor can't hold. Such a file is only shown, never saved over.
    func survives(asShown editorText: String) -> Bool { encoded(editorText) == bytes }

    var changedOnDisk: Bool {
        guard let now = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return false }
        return now != bytes
    }
}
