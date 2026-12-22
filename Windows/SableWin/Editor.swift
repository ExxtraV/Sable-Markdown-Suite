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
    nonisolated(unsafe) static var bodySize: Float = 14
    nonisolated(unsafe) static var theme = ThemePalette.named("midnight") { didSet { colors = Colors(theme) } }
    nonisolated(unsafe) private static var colors = Colors(theme)
    nonisolated(unsafe) static var lineSpacing: Float = 0.3
    nonisolated(unsafe) static var dimsMarkers = true

    private var units: [UInt16] = []
    private var previous: NSString = ""
    private var blocks: [MarkdownSpan] = []
    private var frontMatterEnd = 0
    /// Dims everything but the paragraph being written.
    var focusing = false { didSet { if focusing != oldValue { restyleAll() } } }
    private var focus = NSRange(location: 0, length: 0)
    /// Whether the text around that paragraph fades the farther away it is, or dims evenly.
    nonisolated(unsafe) static var fadesGradually = true
    /// The lines near that paragraph and their colors. Every other line outside it has faded as far as text does.
    private var tints: [(range: NSRange, color: UInt32)] = []
    /// Where the fade was measured from and what came of it, for the self-test.
    var fadeReport: String { "focus \(focus), " + tints.map { "\($0.range.location)+\($0.range.length):\(String($0.color & 255, radix: 16)) y\(sable_line_y(Int32($0.range.location)))" }.joined(separator: " ") }
    /// Set by an edit. The window only knows its new lines once the edit is over, so `edited` does the fading.
    private var fadeIsStale = false
    /// Where the text last changed, until the lists there have been counted again.
    private var uncounted: NSRange?
    private var counting = false, stepping = false
    /// The text just before a list was counted again and just after, so undo and redo pass through both at once.
    private var countedFrom: [Int: Int] = [:], countedTo: [Int: Int] = [:]
    /// The looks last given to some lines, so the next keystroke there changes only what differs.
    private var painted: (range: NSRange, looks: [SableFormat])?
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
        (countedFrom, countedTo) = ([:], [:])
        restyleAll()
    }

    func restyleAll() {
        units = Self.read()
        uncounted = nil
        if units.isEmpty { var plain = Self.plain; sable_set_base(&plain) }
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
        let before = units, oldLength = units.count
        units = now
        if !counting, !stepping { uncounted = NSRange(location: prefix, length: now.count - suffix - prefix) }
        let text = Self.markdown(now[...])
        var edit = EditTracker()
        edit.record(editedRange: NSRange(location: prefix, length: now.count - suffix - prefix), length: now.count)
        guard case let .region(range, old) = IncrementalStyling.plan(previous: .init(text: previous, frontMatterEnd: frontMatterEnd), text: text as NSString, edit: edit) else {
            styleEverything(text)
            fadeIsStale = true
            return true
        }
        blocks = IncrementalStyling.shift(blocks, editStart: prefix, oldEditEnd: oldLength - suffix, delta: now.count - oldLength, oldLength: oldLength)
        previous = text as NSString
        regionPasses += 1
        let was = moved(focus, from: prefix, to: oldLength - suffix, by: now.count - oldLength)
        tints = tints.map { (moved($0.range, from: prefix, to: oldLength - suffix, by: now.count - oldLength), $0.color) }
        focus = focusRange()
        // Typing a letter beside the same letter reads the same whichever of the two is new, so every place the edit could
        // have happened counts as new.
        let added = now.count - suffix - prefix, removed = oldLength - suffix - prefix
        var first = prefix
        if added == 0 || removed == 0 {
            let step = max(added, removed)
            let longer = added > 0 ? now : before
            while first > range.location, longer[first - 1] == longer[first - 1 + step] { first -= 1 }
        }
        paint(range, spans: spans(in: range), after: Edit(old: old, inserted: NSRange(location: first, length: prefix + added - first)))
        if focusing, focus != was { repaint(was); repaint(focus) }
        fadeIsStale = true
        return true
    }

    private func styleEverything(_ text: String) {
        previous = text as NSString
        blocks = MarkdownSyntax.blocks(in: text)
        frontMatterEnd = max(NSMaxRange(MarkdownLines.frontMatterRange(in: text)), Prose.frontMatterEnd(in: text))
        fullPasses += 1
        focus = focusRange()
        let whole = NSRange(location: 0, length: units.count)
        paint(whole, spans: MarkdownSyntax.spans(in: text, range: whole, blocks: blocks))
        fade()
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

    // MARK: Focus

    /// The cursor moved without the text changing.
    func cursorMoved() {
        guard focusing else { return }
        var start: Int32 = 0, end: Int32 = 0
        sable_get_selection(&start, &end)
        guard start == end else { return } // selecting text shouldn't change what's lit
        let old = focus
        focus = focusRange()
        guard focus != old else { return }
        repaint(old)
        repaint(focus)
        fade()
    }

    /// Colors the lines around the paragraph being written by how far they are from it, on the Mac editor's curve. Past
    /// twenty lines or so they are all alike, so this costs the same in a short story and a whole novel, and scrolling
    /// costs nothing.
    func fade() {
        fadeIsStale = false
        guard focusing, Self.fadesGradually, NSMaxRange(focus) <= units.count else { return }
        let theme = Self.theme, levels = ThemePalette.dimLevels(dark: theme.dark, increasedContrast: false)
        let reach = Double(sable_pixels(Self.bodySize * 20))
        func color(_ distance: Int32) -> UInt32 {
            let part = min(1, max(0, Double(distance) / reach))
            let alpha = levels.focusNear + (levels.focusFloor - levels.focusNear) * (part * part * (3 - 2 * part))
            return Self.color(theme.inkColor.over(theme.paperColor, alpha: alpha))
        }
        var wanted: [(range: NSRange, color: UInt32)] = []
        var line = Int32(focus.location)
        let top = sable_line_y(line)
        var bottom = top
        while line > 0, Double(top - bottom) < reach {
            let start = sable_line_start(line - 1)
            guard start < line else { break }
            wanted.append((NSRange(location: Int(start), length: Int(line - start)), color(top - bottom)))
            line = start
            bottom = sable_line_y(line)
        }
        line = Int32(NSMaxRange(focus))
        let end = Int32(units.count), under = sable_line_y(line)
        while line < end {
            let distance = sable_line_y(line) - under
            guard Double(distance) < reach else { break }
            let next = sable_next_line(line)
            guard next > line else { break }
            wanted.append((NSRange(location: Int(line), length: Int(next - line)), color(distance)))
            line = next
        }

        let all = tints + wanted
        let first = all.map(\.range.location).min() ?? 0, last = min(units.count, all.map { NSMaxRange($0.range) }.max() ?? 0)
        guard first < last else { return }
        func colors(_ tints: [(range: NSRange, color: UInt32)]) -> [UInt32] {
            var colors = [UInt32](repeating: Self.colors.farthest, count: last - first)
            for tint in tints { for index in tint.range.location..<min(last, NSMaxRange(tint.range)) { colors[index - first] = tint.color } }
            return colors
        }
        let old = colors(tints), new = colors(wanted)
        tints = wanted
        if let painted, wanted.contains(where: { NSIntersectionRange($0.range, painted.range).length > 0 }) { self.painted = nil }
        guard old != new else { return }
        sable_begin_styling()
        var index = 0
        while index < new.count {
            guard old[index] != new[index], !NSLocationInRange(first + index, focus) else { index += 1; continue }
            var next = index + 1
            while next < new.count, new[next] == new[index], old[next] != new[next], !NSLocationInRange(first + next, focus) { next += 1 }
            sable_tint(Int32(first + index), Int32(first + next), new[index])
            index = next
        }
        sable_end_styling()
    }

    /// The paragraph holding the cursor. QuillCore gets only the text between the nearest empty lines, which is all it
    /// would look at, instead of a copy of the whole manuscript.
    private func focusRange() -> NSRange {
        guard focusing else { return NSRange(location: 0, length: 0) }
        var first: Int32 = 0, last: Int32 = 0
        sable_get_selection(&first, &last)
        let caret = min(max(0, Int(last)), units.count)
        var start = caret, end = caret
        while start > 0, !(units[start - 1] == 13 && start < units.count && units[start] == 13) { start -= 1 }
        while end < units.count, !(units[end] == 13 && end + 1 < units.count && units[end + 1] == 13) { end += 1 }
        end = min(units.count, end + 2)
        let local = FocusParagraph.range(in: Self.markdown(units[start..<end]), caret: caret - start)
        return NSRange(location: start + local.location, length: local.length)
    }

    /// Where a range is after the text from `start` to `end` grew by `delta`.
    private func moved(_ range: NSRange, from start: Int, to end: Int, by delta: Int) -> NSRange {
        let first = range.location <= start ? range.location : range.location >= end ? range.location + delta : start
        let last = NSMaxRange(range) >= end ? NSMaxRange(range) + delta : min(NSMaxRange(range), start)
        return NSRange(location: first, length: max(0, last - first))
    }

    private func repaint(_ range: NSRange) {
        var first = min(range.location, units.count), last = min(NSMaxRange(range), units.count)
        while first > 0, units[first - 1] != 13 { first -= 1 }
        while last < units.count, last == first || units[last - 1] != 13 { last += 1 }
        let lines = NSRange(location: first, length: last - first)
        if lines.length > 0 { paint(lines, spans: spans(in: lines)) }
    }

    // MARK: Painting

    static func color(_ rgb: RGB) -> UInt32 {
        func byte(_ value: Double) -> UInt32 { UInt32((min(1, max(0, value)) * 255).rounded()) }
        return byte(rgb.red) | byte(rgb.green) << 8 | byte(rgb.blue) << 16
    }
    static var paper: UInt32 { colors.paper }
    static var ink: UInt32 { colors.ink }
    static var muted: UInt32 { colors.muted }
    static var quiet: UInt32 { colors.marker }
    static var linkColor: UInt32 { colors.link }

    /// The theme's colors, blended with its paper the way the Mac editor's see-through ones look.
    private struct Colors {
        let paper, ink, marker, muted, shade, link: UInt32
        /// Each of those as it looks outside the paragraph being written.
        let faded: [UInt32: UInt32]
        /// Text far from that paragraph, when it fades gradually.
        let farthest: UInt32

        init(_ theme: ThemeSpec) {
            let levels = ThemePalette.dimLevels(dark: theme.dark, increasedContrast: false)
            func blend(_ alpha: Double) -> RGB { theme.inkColor.over(theme.paperColor, alpha: alpha) }
            let linkColor = RGB(hex: theme.dark ? "7FB2F0" : "1F5FA8")!
            paper = Editor.color(theme.paperColor)
            ink = Editor.color(theme.inkColor)
            marker = Editor.color(blend(levels.marker))
            muted = Editor.color(blend(levels.muted))
            shade = Editor.color(blend(0.1))
            farthest = Editor.color(blend(levels.focusFloor))
            link = Editor.color(linkColor)
            faded = Dictionary([theme.inkColor, blend(levels.marker), blend(levels.muted), linkColor].map {
                (Editor.color($0), Editor.color($0.over(theme.paperColor, alpha: levels.focusEven)))
            }, uniquingKeysWith: { first, _ in first })
        }
    }

    static var plain: SableFormat {
        SableFormat(start: 0, end: 0, color: colors.ink, background: SABLE_NO_COLOR, size: bodySize,
                    bold: 0, italic: 0, strike: 0, underline: 0, mono: 0)
    }

    /// Where some lines were before an edit, and the characters that could be ones the edit put in.
    private struct Edit { var old: NSRange, inserted: NSRange }

    /// Works out each character's look first, in the order the Mac editor layers its attributes, then sends the window
    /// one run at a time.
    private func paint(_ range: NSRange, spans: [MarkdownSpan], after edit: Edit? = nil) {
        let plain = Self.plain, colors = Self.colors
        var looks = [SableFormat](repeating: plain, count: range.length)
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
            case .code: change(span.range) { $0.mono = 1; $0.size = Self.bodySize * 0.87; $0.background = colors.shade }
            case .link: change(span.content) { $0.color = colors.link; $0.underline = 1 }
            case .quote: change(span.range) { $0.color = colors.muted }
            case .strike: change(span.content) { $0.strike = 1 }
            case .rule: change(span.range) { $0.color = colors.marker }
            case .comment, .image: change(span.range) { $0.color = colors.muted; $0.italic = 1 }
            case let .task(done):
                change(span.content) { $0.color = colors.link; $0.mono = 1 }
                if done { change(NSRange(location: NSMaxRange(span.content), length: NSMaxRange(span.range) - NSMaxRange(span.content))) { $0.color = colors.muted } }
            case .table: change(span.range) { $0.mono = 1; $0.size = Self.bodySize * 0.86 }
            case .footnote: change(span.range) { $0.color = colors.link; $0.size = Self.bodySize * 0.8 }
            case .heading, .list: break
            }
        }
        if Self.dimsMarkers { for span in spans { for marker in span.markers { change(marker) { $0.color = colors.marker } } } }

        if focusing {
            for index in looks.indices where !NSLocationInRange(range.location + index, focus) {
                looks[index].color = Self.fadesGradually ? colors.farthest : colors.faded[looks[index].color] ?? looks[index].color
            }
        }

        // What each character already looks like, where that's known: everything but the new characters, when these lines
        // were the last ones painted. Repainting only the differences keeps the line from being laid out again.
        var known: ArraySlice<SableFormat>?
        if let edit, let painted, edit.old.location == range.location, NSIntersectionRange(painted.range, edit.old) == edit.old {
            let start = edit.old.location - painted.range.location
            known = painted.looks[start..<(start + edit.old.length)]
        }
        let grown = range.length - (edit?.old.length ?? 0)
        func isCurrent(_ index: Int) -> Bool {
            guard let known, let edit else { return false }
            let position = range.location + index
            if position >= edit.inserted.location, position < NSMaxRange(edit.inserted) { return false }
            let before = position < edit.inserted.location ? index : index - grown
            return Self.same(known[known.startIndex + before], looks[index])
        }

        sable_begin_styling()
        let lines = known == nil ? range : edit!.inserted
        if known == nil || units[lines.location..<NSMaxRange(lines)].contains(13) {
            sable_format_paragraphs(Int32(lines.location), Int32(NSMaxRange(lines)), 1 + Self.lineSpacing, Self.bodySize * 0.35)
        }
        if known == nil {
            // The plain look first, so a passage with little markup takes only a few more calls.
            var base = plain
            base.start = Int32(range.location)
            base.end = Int32(NSMaxRange(range))
            sable_format(&base)
        }
        func needsPaint(_ index: Int) -> Bool { known == nil ? !Self.same(looks[index], plain) : !isCurrent(index) }
        var index = 0
        while index < looks.count {
            guard needsPaint(index) else { index += 1; continue }
            var next = index + 1
            while next < looks.count, needsPaint(next), Self.same(looks[next], looks[index]) { next += 1 }
            var run = looks[index]
            run.start = Int32(range.location + index)
            run.end = Int32(range.location + next)
            sable_format(&run)
            index = next
        }
        sable_end_styling()
        painted = (range, looks)
        tints = range.length == units.count ? [] : tints.filter { NSIntersectionRange($0.range, range).length == 0 }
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

    // MARK: Counting lists

    /// What has to wait until an edit is finished.
    func edited() {
        countLists()
        if fadeIsStale { fade() }
    }

    /// Puts the numbers of a list back in order, as the Mac editor does.
    private func countLists() {
        guard let range = uncounted else { return }
        uncounted = nil
        guard NSMaxRange(range) <= units.count else { return }
        // First with just the lines nearby, which is nearly always enough to see that there is nothing to count.
        func start(of position: Int) -> Int {
            var start = position
            while start > 0, units[start - 1] != 13 { start -= 1 }
            return start
        }
        func end(of position: Int) -> Int {
            var end = position
            while end < units.count, units[end] != 13 { end += 1 }
            return min(units.count, end + 1)
        }
        func mayBeListed(_ start: Int) -> Bool {
            guard start < units.count else { return true }
            let first = units[start]
            return first == 13 || first == 32 || first == 9 || (48...57).contains(first) || first == 42 || first == 43 || first == 45
        }
        var first = start(of: range.location), last = end(of: NSMaxRange(range))
        while first > 0, mayBeListed(start(of: first - 1)) { first = start(of: first - 1) }
        while last < units.count, mayBeListed(last) { last = end(of: last) }
        // The line break before them keeps them from looking like the start of the file, where front matter goes.
        let near = NSRange(location: range.location - first + 1, length: range.length)
        guard MarkdownEditing.renumber(in: "\n" + Self.markdown(units[first..<last]), around: near, selection: near) != nil else { return }
        var from: Int32 = 0, to: Int32 = 0
        sable_get_selection(&from, &to)
        guard let edit = MarkdownEditing.renumber(in: previous as String, around: range, selection: NSRange(location: Int(from), length: Int(to - from))) else { return }
        let before = units.hashValue
        counting = true
        sable_end_undo_step()
        replace(edit.range.location, NSMaxRange(edit.range), with: Array(edit.replacement.replacingOccurrences(of: "\n", with: "\r").utf16),
                select: edit.selection.location, edit.selection.length)
        sable_end_undo_step()
        counting = false
        let after = units.hashValue
        countedTo[before] = after
        countedFrom[after] = before
    }

    /// Undo or redo. A list that counted itself again after an edit goes back together with that edit.
    func step(redo: Bool) {
        stepping = true
        defer {
            stepping = false
            if fadeIsStale { fade() }
        }
        let start = countedFrom.isEmpty ? 0 : units.hashValue
        sable_history(redo ? 1 : 0)
        guard !countedFrom.isEmpty else { return }
        if redo ? countedTo[units.hashValue] != nil : countedFrom[start] == units.hashValue { sable_history(redo ? 1 : 0) }
    }

    // MARK: Bold and italic

    /// Puts a marker on both sides of the selection, or takes it off, or steps out of a passage about to end, by the
    /// same rules as the Mac editor.
    func wrap(_ marker: String) {
        var first: Int32 = 0, last: Int32 = 0
        sable_get_selection(&first, &last)
        let start = Int(first), end = min(Int(last), units.count)
        let mark = Array(marker.utf16), size = mark.count
        guard start >= 0, start <= end else { return }
        func holds(_ position: Int) -> Bool { position >= 0 && position + size <= units.count && Array(units[position..<(position + size)]) == mark }
        if start == end, holds(start) {
            var line = start, stop = start
            while line > 0, units[line - 1] != 13 { line -= 1 }
            while stop < units.count, units[stop] != 13 { stop += 1 }
            if let exit = MarkdownSyntax.exitOffset(in: Self.markdown(units[line..<stop]), selection: NSRange(location: start - line, length: 0), blocks: []) {
                sable_select(Int32(line + exit), Int32(line + exit))
                return
            }
        }
        let selected = Array(units[start..<end])
        sable_end_undo_step()
        if selected.count >= size * 2, holds(start), holds(end - size) {
            replace(start, end, with: Array(selected[size..<(selected.count - size)]), select: start, selected.count - size * 2)
        } else if holds(start - size), holds(end) {
            replace(start - size, end + size, with: selected, select: start - size, selected.count)
        } else {
            replace(start, end, with: mark + selected + mark, select: start + size, selected.count)
        }
        sable_end_undo_step()
        edited()
    }

    private func replace(_ start: Int, _ end: Int, with new: [UInt16], select location: Int, _ length: Int) {
        (new + [0]).withUnsafeBufferPointer { sable_replace(Int32(start), Int32(end), $0.baseAddress!, Int32(new.count)) }
        sable_select(Int32(location), Int32(location + length))
    }

    // MARK: Markdown commands

    /// Makes one of QuillCore's edits, as its own undo step.
    func apply(_ edit: (String, NSRange) -> TextEdit?) {
        var start: Int32 = 0, end: Int32 = 0
        sable_get_selection(&start, &end)
        guard start >= 0, start <= end, Int(end) <= units.count,
              let edit = edit(previous as String, NSRange(location: Int(start), length: Int(end - start))) else { return }
        sable_end_undo_step()
        replace(edit.range.location, NSMaxRange(edit.range), with: Array(edit.replacement.replacingOccurrences(of: "\n", with: "\r").utf16),
                select: edit.selection.location, edit.selection.length)
        sable_end_undo_step()
        edited()
    }

    // MARK: Find

    /// Where `query` appears, whatever its capitals.
    func matches(of query: String) -> [NSRange] { Self.matches(of: query, in: units) }

    static func matches(of query: String, in units: [UInt16]) -> [NSRange] {
        let wanted = query.utf16.map(Self.folded)
        guard let first = wanted.first, wanted.count <= units.count else { return [] }
        let text = units.map(Self.folded)
        var found: [NSRange] = [], index = 0
        while index <= text.count - wanted.count {
            if text[index] == first, text[index..<(index + wanted.count)].elementsEqual(wanted) {
                found.append(NSRange(location: index, length: wanted.count))
                index += wanted.count
            } else { index += 1 }
        }
        return found
    }

    private static func folded(_ unit: UInt16) -> UInt16 {
        if unit < 128 { return unit >= 65 && unit <= 90 ? unit + 32 : unit }
        guard let scalar = Unicode.Scalar(unit) else { return unit }
        let lower = scalar.properties.lowercaseMapping.utf16
        return lower.count == 1 ? lower.first! : unit
    }
}
