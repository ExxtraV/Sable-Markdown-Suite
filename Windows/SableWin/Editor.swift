import CSableWin
import Foundation
import QuillCore

func withUTF16<Result>(_ string: String, _ body: (UnsafePointer<UInt16>, Int32) -> Result) -> Result {
    var units = Array(string.utf16)
    let count = Int32(units.count)
    units.append(0)
    return units.withUnsafeBufferPointer { body($0.baseAddress!, count) }
}

/// Keeps the window's text styled as Markdown. QuillCore finds the spans, and decides how little of the text a keystroke
/// has to restyle, exactly as it does for the Mac editor.
final class Editor {
    static let bodySize: Float = 14
    static let theme = ThemePalette.named("midnight")

    private var units: [UInt16] = []
    private var previous: NSString = ""
    private var blocks: [MarkdownSpan] = []
    private var frontMatterEnd = 0
    private(set) var fullPasses = 0
    private(set) var regionPasses = 0

    /// The text as the window holds it, with "\r" between lines.
    var editorText: String { String(decoding: Self.read(), as: UTF16.self) }

    static func read() -> [UInt16] {
        let capacity = Int(sable_text_length()) + 1
        return Array(unsafeUninitializedCapacity: capacity) { buffer, count in
            count = max(0, min(capacity, Int(sable_get_text(buffer.baseAddress!, Int32(capacity)))))
        }
    }

    func load(_ text: String) {
        // The control refuses new text while it's read-only, as it is after showing a file that can't be saved.
        sable_set_read_only(0)
        withUTF16(text) { sable_set_text($0, $1) }
        restyleAll()
    }

    func restyleAll() {
        units = Self.read()
        let text = Self.markdown(units[...])
        styleEverything(text)
    }

    /// Restyles after an edit: the lines around it, or everything when the edit could change the meaning of text farther
    /// away. Returns false when the text turned out not to have changed.
    @discardableResult
    func textChanged() -> Bool {
        let now = Self.read()
        let shorter = min(units.count, now.count)
        var prefix = 0, suffix = 0
        units.withUnsafeBufferPointer { old in
            now.withUnsafeBufferPointer { new in
                while prefix < shorter, old[prefix] == new[prefix] { prefix += 1 }
                while suffix < shorter - prefix, old[old.count - 1 - suffix] == new[new.count - 1 - suffix] { suffix += 1 }
            }
        }
        guard prefix < max(units.count, now.count) else { return false }
        let oldLength = units.count
        units = now
        let text = Self.markdown(now[...])
        var edit = EditTracker()
        edit.record(editedRange: NSRange(location: prefix, length: now.count - suffix - prefix), length: now.count)
        guard case let .region(range, _) = IncrementalStyling.plan(previous: .init(text: previous, frontMatterEnd: frontMatterEnd), text: text as NSString, edit: edit) else {
            styleEverything(text)
            return true
        }
        blocks = IncrementalStyling.shift(blocks, editStart: prefix, oldEditEnd: oldLength - suffix, delta: now.count - oldLength, oldLength: oldLength)
        previous = text as NSString
        regionPasses += 1
        paint(range, spans: spans(in: range))
        return true
    }

    private func styleEverything(_ text: String) {
        previous = text as NSString
        blocks = MarkdownSyntax.blocks(in: text)
        frontMatterEnd = max(NSMaxRange(MarkdownLines.frontMatterRange(in: text)), Prose.frontMatterEnd(in: text))
        fullPasses += 1
        let whole = NSRange(location: 0, length: units.count)
        paint(whole, spans: MarkdownSyntax.spans(in: text, range: whole, blocks: blocks))
    }

    /// QuillCore counts lines by "\n". One character replaces one, so every position stays the same.
    private static func markdown(_ units: ArraySlice<UInt16>) -> String {
        String(decoding: units.map { $0 == 13 || $0 == 11 ? 10 : $0 }, as: UTF16.self)
    }

    /// The spans in some whole lines, found in a copy of just those lines: on Windows every search converts the text it is
    /// given, so searching a novel for one paragraph's spans would convert the novel a dozen times a keystroke.
    private func spans(in range: NSRange) -> [MarkdownSpan] {
        // The line break before the lines keeps them from looking like the start of the file, where front matter goes.
        let lead = range.location > 0 ? 1 : 0
        let start = range.location - lead
        let local = Self.markdown(units[start..<NSMaxRange(range)])
        let near = MarkdownSyntax.blockParts(in: range, blocks: blocks).map { $0.shifted(by: -start) }
        return MarkdownSyntax.spans(in: local, range: NSRange(location: lead, length: range.length), blocks: near).map { $0.shifted(by: start) }
    }

    // MARK: Painting

    private static func color(_ rgb: RGB) -> UInt32 {
        func byte(_ value: Double) -> UInt32 { UInt32((min(1, max(0, value)) * 255).rounded()) }
        return byte(rgb.red) | byte(rgb.green) << 8 | byte(rgb.blue) << 16
    }
    static let paper = color(theme.paperColor)
    private static let levels = ThemePalette.dimLevels(dark: theme.dark, increasedContrast: false)
    private static let ink = color(theme.inkColor)
    private static let marker = color(theme.inkColor.over(theme.paperColor, alpha: levels.marker))
    private static let muted = color(theme.inkColor.over(theme.paperColor, alpha: levels.muted))
    private static let shade = color(theme.inkColor.over(theme.paperColor, alpha: 0.1))
    private static let link = color(RGB(hex: "7FB2F0")!)

    private static let plain = SableFormat(start: 0, end: 0, color: ink, background: SABLE_NO_COLOR, size: bodySize,
                                           bold: 0, italic: 0, strike: 0, underline: 0, mono: 0)

    /// Works out each character's look first, in the order the Mac editor layers its attributes, then sends the window
    /// one run at a time.
    private func paint(_ range: NSRange, spans: [MarkdownSpan]) {
        var looks = [SableFormat](repeating: Self.plain, count: range.length)
        func change(_ part: NSRange, _ body: (inout SableFormat) -> Void) {
            let part = NSIntersectionRange(part, range)
            for index in (part.location - range.location)..<(NSMaxRange(part) - range.location) where part.length > 0 { body(&looks[index]) }
        }
        for span in spans {
            if case let .heading(level) = span.kind { change(span.range) { $0.size = Self.bodySize + Float(max(0, 4 - level)) * 2.25; $0.bold = 1 } }
        }
        for span in spans {
            switch span.kind {
            case .bold: change(span.content) { $0.bold = 1 }
            case .italic: change(span.content) { $0.italic = 1 }
            case .boldItalic: change(span.content) { $0.bold = 1; $0.italic = 1 }
            case .code: change(span.range) { $0.mono = 1; $0.size = Self.bodySize * 0.87; $0.background = Self.shade }
            case .link: change(span.content) { $0.color = Self.link; $0.underline = 1 }
            case .quote: change(span.range) { $0.color = Self.muted }
            case .strike: change(span.content) { $0.strike = 1 }
            case .rule: change(span.range) { $0.color = Self.marker }
            case .comment, .image: change(span.range) { $0.color = Self.muted; $0.italic = 1 }
            case let .task(done):
                change(span.content) { $0.color = Self.link; $0.mono = 1 }
                if done { change(NSRange(location: NSMaxRange(span.content), length: NSMaxRange(span.range) - NSMaxRange(span.content))) { $0.color = Self.muted } }
            case .table: change(span.range) { $0.mono = 1; $0.size = Self.bodySize * 0.86 }
            case .footnote: change(span.range) { $0.color = Self.link; $0.size = Self.bodySize * 0.8 }
            case .heading, .list: break
            }
        }
        for span in spans { for marker in span.markers { change(marker) { $0.color = Self.marker } } }

        sable_begin_styling()
        let end = Int32(NSMaxRange(range))
        sable_format_paragraphs(Int32(range.location), end, 1.3, Self.bodySize * 0.35)
        // The plain look first, so a passage with little markup takes only a few more calls.
        var base = Self.plain
        base.start = Int32(range.location)
        base.end = end
        sable_format(&base)
        var index = 0
        while index < looks.count {
            var next = index + 1
            while next < looks.count, Self.same(looks[next], looks[index]) { next += 1 }
            if !Self.same(looks[index], Self.plain) {
                var run = looks[index]
                run.start = Int32(range.location + index)
                run.end = Int32(range.location + next)
                sable_format(&run)
            }
            index = next
        }
        sable_end_styling()
    }

    static func same(_ a: SableFormat, _ b: SableFormat) -> Bool {
        a.color == b.color && a.background == b.background && abs(a.size - b.size) < 0.26 && a.bold == b.bold && a.italic == b.italic
            && a.strike == b.strike && a.underline == b.underline && a.mono == b.mono
    }

    // MARK: Return

    /// Continues a list or quote. Only the line being split matters, so only that line is handed over.
    func newline() -> Bool {
        var start: Int32 = 0, end: Int32 = 0
        sable_get_selection(&start, &end)
        guard start >= 0, start <= end, Int(end) <= units.count else { return false }
        var first = Int(start), last = Int(end)
        while first > 0, units[first - 1] != 13 { first -= 1 }
        while last < units.count, units[last] != 13 { last += 1 }
        let selection = NSRange(location: Int(start) - first, length: Int(end - start))
        guard let edit = MarkdownEditing.newline(in: Self.markdown(units[first..<last]), selection: selection) else { return false }
        withUTF16(edit.replacement.replacingOccurrences(of: "\n", with: "\r")) {
            sable_replace(Int32(first + edit.range.location), Int32(first + NSMaxRange(edit.range)), $0, $1)
        }
        sable_select(Int32(first + edit.selection.location), Int32(first + NSMaxRange(edit.selection)))
        return true
    }
}
