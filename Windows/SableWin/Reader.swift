import CSableWin
import Foundation
import QuillCore

/// Reading mode: the same page the Mac app shows, from the same blocks, with the Markdown marks gone.
final class Reader {
    private(set) var units: [UInt16] = []
    private var map = ReadingMap()
    private var links: [(range: NSRange, address: String)] = []
    /// Where the page was put when it opened. If it's still there on the way out, the editor stays exactly as it was.
    private var opened: Int32 = 0

    /// Fills the page from the document's text, with "\r" between lines.
    func show(_ text: String) {
        let size = Editor.bodySize, spacing = Editor.lineSpacing
        var formats: [SableFormat] = [], paragraphs: [(start: Int32, end: Int32, indent: Float, centered: Bool)] = []
        units = []; links = []; map = ReadingMap()

        func append(_ runs: [MarkdownRun], size points: Float = Editor.bodySize, color: UInt32 = Editor.ink, bold: Bool = false, mono: Bool = false,
                    indent: Float = 0, centered: Bool = false, prefix: String = "") {
            let start = units.count
            for run in [MarkdownRun(text: prefix)] + runs {
                let first = units.count
                // Nothing in a run may end the paragraph, or the page and the map would disagree.
                units += run.text.utf16.map { (10...13).contains($0) || $0 == 0x2028 || $0 == 0x2029 ? 32 : $0 }
                guard units.count > first else { continue }
                var look = Editor.plain
                (look.start, look.end) = (Int32(first), Int32(units.count))
                look.color = color
                look.size = run.code || mono ? points * 0.88 : points
                look.mono = run.code || mono ? 1 : 0
                look.bold = bold || run.bold ? 1 : 0
                look.italic = run.italic ? 1 : 0
                look.strike = run.strike ? 1 : 0
                if let address = run.link, Self.isSafe(address) {
                    look.color = Editor.linkColor
                    look.underline = 1
                    links.append((NSRange(location: first, length: units.count - first), address))
                }
                if !Editor.same(look, Editor.plain) { formats.append(look) }
            }
            units.append(13)
            if indent > 0 || centered { paragraphs.append((Int32(start), Int32(units.count), indent, centered)) }
        }

        let step = size * 0.95
        for located in MarkdownBlocks.located(text.replacingOccurrences(of: "\r", with: "\n")) {
            let start = units.count
            switch located.block {
            case let .paragraph(runs): append(runs)
            case let .heading(level, runs): append(runs, size: size + Float(max(1, 5 - level)) * 2.25, bold: true)
            case let .quote(runs): append(runs, color: Editor.muted, indent: step)
            case let .bullet(runs, depth): append(runs, indent: Float(depth) * step, prefix: "•  ")
            case let .numbered(number, runs, depth): append(runs, indent: Float(depth) * step, prefix: "\(number).  ")
            case let .task(done, runs, depth): append(runs, indent: Float(depth) * step, prefix: (done ? "☑" : "☐") + "  ")
            case .sceneBreak: append([MarkdownRun(text: "*  *  *")], color: Editor.quiet, centered: true)
            case let .code(code): for line in code.components(separatedBy: "\n") { append([MarkdownRun(text: line)], mono: true) }
            case let .table(rows, _): for row in rows { append([MarkdownRun(text: row.joined(separator: "   "))], color: Editor.muted, mono: true) }
            case let .image(alt, _): append([MarkdownRun(text: alt.isEmpty ? "[Image]" : "[Image: \(alt)]", italic: true)], color: Editor.muted)
            }
            map.add(source: located.range, page: NSRange(location: start, length: units.count - start))
        }
        if !units.isEmpty { units.removeLast() } // the page ends its last paragraph itself

        (units + [0]).withUnsafeBufferPointer { sable_page_begin($0.baseAddress!, Int32(units.count)) }
        let end = Int32(units.count + 1)
        var plain = Editor.plain
        (plain.start, plain.end) = (0, end)
        sable_format(&plain)
        sable_page_paragraph(0, end, 1 + spacing, size * 0.8, 0, 0)
        for part in paragraphs { sable_page_paragraph(part.start, part.end, 1 + spacing, size * 0.8, part.indent, part.centered ? 1 : 0) }
        for var format in formats { sable_format(&format) }
        sable_page_end()
    }

    /// Swaps the page in for the editor, open at the same paragraph.
    func open(_ text: String) {
        let top = Int(sable_top_position())
        show(text)
        sable_show_reading(1)
        sable_scroll_to_position(top == 0 ? 0 : Int32(map.pageOffset(forSource: top)))
        opened = sable_top_position()
    }

    func close() {
        let top = sable_top_position()
        sable_show_reading(0)
        if top != opened { sable_scroll_to_position(top == 0 ? 0 : Int32(map.sourceOffset(forPage: Int(top)))) }
    }

    /// Draws the page again after its look or its text changed, holding its place.
    func refresh(_ text: String) {
        let top = sable_top_position(), moved = top != opened
        show(text)
        sable_scroll_to_position(top)
        if !moved { opened = sable_top_position() }
    }

    func link(at position: Int) -> String? { links.first { NSLocationInRange(position, $0.range) }?.address }

    static func isSafe(_ address: String) -> Bool {
        guard let scheme = URL(string: address)?.scheme?.lowercased() else { return false }
        return ["https", "http", "mailto"].contains(scheme)
    }
}
