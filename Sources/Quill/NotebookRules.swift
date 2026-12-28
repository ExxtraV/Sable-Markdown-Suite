import AppKit
import QuillCore

/// The ruled lines and margin line of notebook mode. They sit under the text inside the scroll view's clip view, so they
/// scroll with the words. The view covers the visible page and one more above and below, and moves only when the page
/// scrolls past that, so a novel costs no more to rule than a note.
final class NotebookRulesView: NSView {
    /// Everything the drawing depends on, in the clip view's coordinates.
    struct Ruling: Equatable {
        var page: NotebookPage
        var textTop: CGFloat, marginX: CGFloat
        var dark: Bool, ink: NSColor
    }
    private(set) var ruling: Ruling?

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }

    func cover(_ visible: NSRect, with ruling: Ruling) {
        let covered = visible.minY >= frame.minY && visible.maxY <= frame.maxY
        if !covered || frame.minX != visible.minX || frame.width != visible.width {
            frame = NSRect(x: visible.minX, y: (visible.minY - visible.height).rounded(), width: visible.width, height: (visible.height * 3).rounded(.up))
            needsDisplay = true
        }
        if ruling != self.ruling {
            self.ruling = ruling
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ruling else { return }
        ruling.ink.withAlphaComponent(ThemePalette.notebookRuleOpacity).setFill()
        let rules = ruling.page.rules(from: Double(frame.minY + dirtyRect.minY) - 1, to: Double(frame.minY + dirtyRect.maxY), textTop: Double(ruling.textTop))
        for y in rules { NSRect(x: dirtyRect.minX, y: CGFloat(y) - frame.minY, width: dirtyRect.width, height: 1).fill(using: .sourceOver) }
        NSColor(rgb: ThemePalette.notebookMargin(dark: ruling.dark)).withAlphaComponent(ThemePalette.notebookMarginOpacity).setFill()
        NSRect(x: ruling.marginX - frame.minX, y: dirtyRect.minY, width: 1.5, height: dirtyRect.height).fill(using: .sourceOver)
    }
}

extension WritingTextView {
    /// The page's measurements in notebook mode, or nil when the page is plain.
    var notebookPage: NotebookPage? {
        guard notebook else { return nil }
        let font = bodyFont
        return NotebookPage(ascent: Double(font.ascender), descent: Double(-font.descender), bodySize: bodySize, spacingRatio: lineSpacingRatio)
    }

    /// Puts the rules under the visible page, or takes them away.
    func updateNotebookRules() {
        guard let clip = enclosingScrollView?.contentView, let page = style.notebookPage else {
            notebookRules?.removeFromSuperview()
            notebookRules = nil
            return
        }
        let rules = notebookRules ?? NotebookRulesView(frame: .zero)
        if rules.superview !== clip {
            clip.addSubview(rules, positioned: .below, relativeTo: self)
            notebookRules = rules
        }
        let corner = clip.convert(textContainerOrigin, from: self)
        let padding = textContainer?.lineFragmentPadding ?? 0
        let theme = WritingTheme.named(themeName)
        rules.cover(clip.bounds, with: .init(page: page, textTop: corner.y, marginX: CGFloat(page.marginLine(textLeft: Double(corner.x + padding))),
                                             dark: theme.dark, ink: theme.foreground))
    }
}

/// In notebook mode every line is exactly one pitch tall, or two for a large heading, with its baseline just above a rule,
/// so a heading, a bit of code, or a word in a fallback font can't push the text off the rules.
extension WritingTextView: @preconcurrency NSLayoutManagerDelegate {
    func layoutManager(_ layoutManager: NSLayoutManager, shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<NSRect>,
                       lineFragmentUsedRect: UnsafeMutablePointer<NSRect>, baselineOffset: UnsafeMutablePointer<CGFloat>,
                       in textContainer: NSTextContainer, forGlyphRange glyphRange: NSRange) -> Bool {
        guard let page = style.notebookPage else { return false }
        let start = layoutManager.characterIndexForGlyph(at: glyphRange.location)
        let font = layoutManager.textStorage?.attribute(.font, at: start, effectiveRange: nil) as? NSFont
        let lines = page.lines(forTextSize: Double(font?.pointSize ?? 0))
        lineFragmentRect.pointee.size.height = CGFloat(page.pitch) * CGFloat(lines)
        baselineOffset.pointee = CGFloat(page.baseline(lines: lines))
        // The caret is as tall as the used part of the line. On a heading's two lines, that starts at the top of its letters.
        let above = lines == 1 ? 0 : max(0, baselineOffset.pointee - (font?.ascender ?? 0)).rounded(.down)
        lineFragmentUsedRect.pointee.origin.y = lineFragmentRect.pointee.minY + above
        lineFragmentUsedRect.pointee.size.height = lineFragmentRect.pointee.height - above
        return true
    }
}
