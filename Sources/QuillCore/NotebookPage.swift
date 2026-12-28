import Foundation

/// The measurements of a ruled notebook page. Every line of text is one `pitch` tall and every baseline sits `baseline`
/// below the top of its line, whatever its font, so the words always rest on the rules. Whole points only, so ten
/// thousand lines down the page the text and the rules still agree.
public struct NotebookPage: Equatable, Sendable {
    /// From one rule to the next.
    public let pitch: Double
    /// How far below the top of its line text sits.
    public let baseline: Double
    /// How far below the baseline the rule is drawn, so letters stand just above it.
    public let gap: Double

    /// `ascent` and `descent` are the body font's, both positive; `spacingRatio` is Writing Style's line spacing.
    public init(ascent: Double, descent: Double, bodySize: Double, spacingRatio: Double) {
        pitch = max(8, (ascent + descent + bodySize * max(0, spacingRatio)).rounded(.up))
        gap = max(1, (bodySize * 0.1).rounded())
        // Letters that hang below the line keep their room; the rest of the pitch is above the words.
        baseline = pitch - max(descent, gap + 1).rounded(.up)
    }

    /// The size of a heading `steps` ranks above the body (3 for a title, 0 for the smallest). On a plain page each step is
    /// 3 points. Here a title still has to fit between two rules, so the steps shrink together and every rank stays distinct.
    public func headingSize(steps: Int, bodySize: Double) -> Double {
        let tallest = pitch * 0.9
        let step = min(3, max(0, (tallest - bodySize) / 3))
        return min(bodySize + Double(steps) * step, tallest)
    }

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
