import Foundation

/// The measurements of a ruled notebook page. Every line of text is one `pitch` tall (two for a large heading) and rests
/// at the same height above a rule, whatever its font, so the words always rest on the rules. Whole points only, so ten
/// thousand lines down the page the text and the rules still agree.
public struct NotebookPage: Equatable, Sendable {
    /// From one rule to the next.
    public let pitch: Double
    /// How far below the top of its line text sits.
    public let baseline: Double
    /// How far below the baseline the rule is drawn, so letters stand just above it.
    public let gap: Double
    /// The largest text that fits on one ruled line.
    private let tallest: Double

    /// `ascent` and `descent` are the body font's, both positive; `spacingRatio` is Writing Style's line spacing.
    public init(ascent: Double, descent: Double, bodySize: Double, spacingRatio: Double) {
        pitch = max(8, (ascent + descent + bodySize * max(0, spacingRatio)).rounded(.up))
        gap = max(1, (bodySize * 0.1).rounded())
        // Letters that hang below the line keep their room; the rest of the pitch is above the words.
        baseline = pitch - max(descent, gap + 1).rounded(.up)
        tallest = max(bodySize, pitch * 0.9)
    }

    /// How many ruled lines a line of text takes up. The body always takes one; a heading too tall for one takes two and
    /// rests on the second, the way a title is written across two lines by hand.
    public func lines(forTextSize size: Double) -> Int { size > tallest ? 2 : 1 }

    /// How far below the top of a stretch of `lines` ruled lines its text sits: always on the last of them.
    public func baseline(lines: Int) -> Double { Double(lines - 1) * pitch + baseline }

    /// Headings keep the size they have on a plain page, short of outgrowing two ruled lines.
    public func headingSize(_ wanted: Double) -> Double { min(wanted, tallest * 2) }

    /// Where the rules cross the stretch of page from `top` to `bottom`, for text whose first line starts at `textTop`.
    /// The page is ruled above the first line and below the last one too.
    public func rules(from top: Double, to bottom: Double, textTop: Double) -> [Double] {
        guard bottom >= top else { return [] }
        let first = textTop + baseline + gap
        let start = first + ((top - first) / pitch).rounded(.up) * pitch
        return Array(stride(from: start, through: bottom, by: pitch))
    }

    /// Where the margin line stands, to the left of text that starts at `textLeft`.
    public func marginLine(textLeft: Double) -> Double { (textLeft - min(pitch * 0.75, textLeft / 2)).rounded() }
}
