import Foundation

/// Notebook mode's measurements: rules a whole number of points apart, text that sits just above them, and rules that
/// land in the same places however the page is scrolled.
/// Compile: swiftc Sources/QuillCore/NotebookPage.swift scripts/check-notebook.swift
@main enum NotebookChecks {
    static func main() {
        for size in stride(from: 9.0, through: 60, by: 0.7) {
            for ratio in [0.1, 0.28, 0.65] {
                // Metrics of an ordinary book face, a tall handwriting face, and one with almost no descent.
                for (ascent, descent) in [(0.98, 0.24), (1.25, 0.5), (0.8, 0.02)] {
                    let page = NotebookPage(ascent: ascent * size, descent: descent * size, bodySize: size, spacingRatio: ratio)
                    precondition(page.pitch == page.pitch.rounded() && page.baseline == page.baseline.rounded() && page.gap == page.gap.rounded(), "Whole points only")
                    precondition(page.pitch >= (ascent + descent) * size, "A line of text fits between two rules")
                    precondition(page.baseline >= ascent * size - 1.5, "Letters don't reach into the line above (\(page), \(size))")
                    precondition(page.baseline + page.gap < page.pitch, "The rule is inside its own line")
                    precondition(page.lines(forTextSize: size) == 1, "The body takes one ruled line")
                    for heading in [size + 3, size + 6, size + 9] {
                        let lines = page.lines(forTextSize: page.headingSize(heading))
                        precondition(page.headingSize(heading) <= Double(lines) * max(size, page.pitch * 0.9), "A heading fits in the lines it takes")
                        precondition(size < 12 || page.headingSize(heading) == heading, "A heading is as large as on a plain page")
                        precondition(page.baseline(lines: lines) == Double(lines - 1) * page.pitch + page.baseline, "And rests on the last of them")
                    }
                }
            }
        }

        let page = NotebookPage(ascent: 18, descent: 5, bodySize: 19, spacingRatio: 0.28)
        let all = page.rules(from: 0, to: 2000, textTop: 84)
        precondition(all.contains(84 + page.baseline + page.gap), "A rule under the first line of text")
        precondition(all.first! < page.pitch && all.first! >= 0, "Ruled from the top of the page, above the text")
        precondition(zip(all, all.dropFirst()).allSatisfy { $1 - $0 == page.pitch }, "Evenly spaced")
        for top in stride(from: 0.0, through: 900, by: 13) {
            let part = page.rules(from: top, to: top + 300, textTop: 84)
            precondition(part == all.filter { $0 >= top && $0 <= top + 300 }, "Any stretch of the page has the same rules")
        }
        // Ten thousand lines down, exactly on the same grid.
        let far = page.rules(from: 84 + 10_000 * page.pitch, to: 84 + 10_001 * page.pitch, textTop: 84)
        precondition(far.first == 84 + 10_000 * page.pitch + page.baseline + page.gap, "No drift in a long manuscript")
        precondition(page.rules(from: 10, to: 5, textTop: 84).isEmpty, "Nothing to rule")
        precondition(page.marginLine(textLeft: 200) < 200 && page.marginLine(textLeft: 28) >= 14, "The margin line stays on the page in a narrow window")
        print("Notebook checks passed")
    }
}
