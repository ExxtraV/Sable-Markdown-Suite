import XCTest
@testable import QuillCore

/// The reader Windows uses in place of Apple's Markdown parser.
final class MarkdownRunTests: XCTestCase {
    private let samples = [
        "", "plain words", "a *b* c", "**b** and *i*", "***both***", "`code *x*`", "~~gone~~", "2 * 3 * 4", "snake_case_name",
        "_so_ it goes", "a \\*star\\*", "[a link](https://example.com)", "**bold *and* italic**", "🌙 *moon* é"
    ]

    func testMarksBecomeStyles() {
        XCTAssertEqual(MarkdownBlocks.spanRuns("a *b* **c**"), [
            MarkdownRun(text: "a "), MarkdownRun(text: "b", italic: true), MarkdownRun(text: " "), MarkdownRun(text: "c", bold: true)
        ])
        XCTAssertEqual(MarkdownBlocks.spanRuns("[a](https://b.c \"d\")"), [MarkdownRun(text: "a", link: "https://b.c")])
        XCTAssertEqual(MarkdownBlocks.spanRuns("[a]()").first?.link, nil)
        XCTAssertEqual(MarkdownBlocks.plain(MarkdownBlocks.spanRuns("`a \\* b`")), "a \\* b")
        XCTAssertEqual(MarkdownBlocks.plain(MarkdownBlocks.spanRuns("2 * 3 * 4")), "2 * 3 * 4")
    }

    func testAgreesWithRuns() {
        // On a Mac this compares it with Apple's parser. Italics inside a link are left out: Apple's drops them.
        for sample in samples { XCTAssertEqual(MarkdownBlocks.spanRuns(sample), MarkdownBlocks.runs(sample), sample) }
    }
}
