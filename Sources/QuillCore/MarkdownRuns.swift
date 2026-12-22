import Foundation

// In a file of its own because the standalone checks that read MarkdownDocument.swift don't all include MarkdownSyntax.
extension MarkdownBlocks {
    /// `runs` without Apple's parser: the spans the editor styles, with their markers taken out. Unlike the editor, which
    /// styles `* this *` too, emphasis here can't begin or end with a space, as in ordinary Markdown.
    static func spanRuns(_ inline: String) -> [MarkdownRun] {
        let units = Array(inline.utf16), source = inline as NSString
        var looks = [MarkdownRun](repeating: MarkdownRun(text: ""), count: units.count)
        var hidden = [Bool](repeating: false, count: units.count)
        func isSpace(_ index: Int) -> Bool { units[index] == 32 || units[index] == 9 }
        for span in MarkdownSyntax.lineSpans(in: inline, range: NSRange(location: 0, length: units.count), blocks: []) {
            let content = span.content.location..<NSMaxRange(span.content)
            let change: (inout MarkdownRun) -> Void
            switch span.kind {
            case .bold: change = { $0.bold = true }
            case .italic: change = { $0.italic = true }
            case .boldItalic: change = { $0.bold = true; $0.italic = true }
            case .strike: change = { $0.strike = true }
            case .code: change = { $0.code = true }
            case .link:
                // `[words](address "title")`: only the address matters here.
                let address = span.destination.map { source.substring(with: $0) }?.split(separator: " ").first
                    .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "<>")) }
                change = { $0.link = address }
            default: continue // the line's own marks were read before its words got here
            }
            switch span.kind {
            case .bold, .italic, .boldItalic, .strike:
                guard let first = content.first, let last = content.last, !isSpace(first), !isSpace(last) else { continue }
            default: break
            }
            for index in content { change(&looks[index]) }
            for marker in span.markers { for index in marker.location..<NSMaxRange(marker) { hidden[index] = true } }
        }
        // A backslash keeps the mark after it as an ordinary character, and isn't shown itself.
        var index = 0
        while index + 1 < units.count {
            let next = units[index + 1]
            let isMark = (33...47).contains(next) || (58...64).contains(next) || (91...96).contains(next) || (123...126).contains(next)
            if units[index] == 92, isMark, !hidden[index], !looks[index].code { hidden[index] = true; index += 1 }
            index += 1
        }
        var result: [MarkdownRun] = [], shown = units.indices.filter { !hidden[$0] }[...]
        while let first = shown.first {
            let same = shown.prefix { looks[$0] == looks[first] }
            var run = looks[first]
            run.text = String(decoding: same.map { units[$0] }, as: UTF16.self)
            result.append(run)
            shown = shown.dropFirst(same.count)
        }
        return result
    }
}
