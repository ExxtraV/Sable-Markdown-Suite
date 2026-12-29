import AppKit
import SwiftUI
import QuillCore

@main enum EditorChecks {
    @MainActor static func main() {
        let editor = WritingTextView(frame: NSRect(x: 0, y: 0, width: 1600, height: 900))
        editor.isRichText = false
        editor.pageWidth = 680
        editor.updatePageMargins()
        precondition(editor.textContainerInset.width == 460)
        editor.string = "# Chapter\n**bold** and *italic* and [link](https://example.com). Really."
        let original = editor.string
        editor.decorate()
        precondition(editor.string == original, "Display styling must not change Markdown")
        let source = original as NSString
        let boldIndex = source.range(of: "bold").location
        let italicIndex = source.range(of: "italic").location
        let bold = editor.textStorage!.attribute(.font, at: boldIndex, effectiveRange: nil) as! NSFont
        let italic = editor.textStorage!.attribute(.font, at: italicIndex, effectiveRange: nil) as! NSFont
        precondition(NSFontManager.shared.traits(of: bold).contains(.boldFontMask))
        precondition(NSFontManager.shared.traits(of: italic).contains(.italicFontMask))
        editor.string = ""
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        editor.markBold(nil)
        precondition(editor.string == "****" && editor.selectedRange().location == 2)
        editor.insertText("promise", replacementRange: editor.selectedRange())
        editor.exitFormatting(nil)
        editor.insertText(" kept", replacementRange: editor.selectedRange())
        precondition(editor.string == "**promise** kept")
        editor.string = "*Tomorrow*"
        editor.setSelectedRange(NSRange(location: 9, length: 0))
        editor.insertNewline(nil)
        editor.insertText("Next", replacementRange: editor.selectedRange())
        precondition(editor.string == "*Tomorrow*\nNext")
        editor.string = "🌙 story"
        editor.setSelectedRange(NSRange(location: 3, length: 5))
        editor.markBold(nil)
        precondition(editor.string == "🌙 **story**")
        editor.markBold(nil)
        precondition(editor.string == "🌙 story")
        editor.string = "First paragraph.\nsoft break.\n\nSecond 🌙 paragraph.\n\nThird."
        editor.setSelectedRange(NSRange(location: 4, length: 0))
        editor.focusParagraph = true
        editor.decorate()
        let layout = editor.layoutManager!
        let second = (editor.string as NSString).range(of: "Second").location
        precondition(layout.temporaryAttribute(.foregroundColor, atCharacterIndex: 1, effectiveRange: nil) == nil)
        precondition(layout.temporaryAttribute(.foregroundColor, atCharacterIndex: second, effectiveRange: nil) != nil)
        editor.setSelectedRange(NSRange(location: second + 2, length: 0))
        editor.updateFocus()
        precondition(layout.temporaryAttribute(.foregroundColor, atCharacterIndex: second, effectiveRange: nil) == nil)
        precondition(layout.temporaryAttribute(.foregroundColor, atCharacterIndex: 1, effectiveRange: nil) != nil)
        editor.focusParagraph = false
        editor.updateFocus()
        precondition(layout.temporaryAttribute(.foregroundColor, atCharacterIndex: 1, effectiveRange: nil) == nil)
        // Gradient focus: text fades with distance from the paragraph being written; classic mode dims evenly.
        let paragraphs = (0..<30).map { "Paragraph \($0) has enough words to wrap onto a second line when the page is a little narrower than usual, so distances are real." }
        editor.string = paragraphs.joined(separator: "\n\n")
        let text = editor.string as NSString
        let middle = text.range(of: "Paragraph 8 ").location + 3
        editor.setSelectedRange(NSRange(location: middle, length: 0))
        editor.focusParagraph = true
        editor.focusGradient = true
        editor.updateFocus()
        func alpha(of label: String) -> CGFloat? {
            let index = text.range(of: label).location + 3
            return (layout.temporaryAttribute(.foregroundColor, atCharacterIndex: index, effectiveRange: nil) as? NSColor)?.alphaComponent
        }
        precondition(alpha(of: "Paragraph 8 ") == nil, "The paragraph being written stays fully visible")
        let neighbor = alpha(of: "Paragraph 9 "), further = alpha(of: "Paragraph 10 "), farthest = alpha(of: "Paragraph 25 ")
        precondition(neighbor != nil && further != nil && farthest != nil)
        precondition(neighbor! > further! && further! > farthest!, "Text fades gradually with distance: \(neighbor!) > \(further!) > \(farthest!)")
        precondition(neighbor! > 0.4 && farthest! < 0.12, "Near text stays readable and far text is quiet")
        precondition(alpha(of: "Paragraph 7 ")! > alpha(of: "Paragraph 4 ")!, "Fades above as well as below")
        editor.focusGradient = false
        editor.updateFocus()
        precondition(alpha(of: "Paragraph 9 ") == alpha(of: "Paragraph 25 ") && alpha(of: "Paragraph 9 ") == CGFloat(editor.dimLevels.focusEven), "Classic focus dims everything evenly")
        // Increase Contrast keeps even the farthest text readable, and the lines beside the paragraph brighter
        let ordinary = editor.dimLevels
        editor.highContrast = true
        editor.updateFocus()
        precondition(alpha(of: "Paragraph 9 ") == CGFloat(editor.dimLevels.focusEven) && editor.dimLevels.focusEven > ordinary.focusEven, "Classic focus is brighter with Increase Contrast")
        editor.focusGradient = true
        editor.updateFocus()
        precondition(alpha(of: "Paragraph 25 ")! >= CGFloat(ThemePalette.dimLevels(dark: true, increasedContrast: true).focusFloor) - 0.001 && alpha(of: "Paragraph 25 ")! > 0.3, "…and so is the far end of the gradient: \(alpha(of: "Paragraph 25 ")!)")
        editor.highContrast = false
        editor.focusGradient = false
        editor.updateFocus()
        editor.focusParagraph = false
        editor.updateFocus()
        precondition(alpha(of: "Paragraph 9 ") == nil)
        // Zoom is per pane: scaling the reference document never resizes the manuscript.
        WritingZoom.set(1, for: WritingZoom.mainKey)
        WritingZoom.set(1.5, for: WritingZoom.parallelKey)
        precondition(WritingZoom.value == 1 && WritingZoom.value(for: WritingZoom.parallelKey) == 1.5)
        WritingZoom.set(1.2, for: WritingZoom.mainKey)
        precondition(WritingZoom.value(for: WritingZoom.parallelKey) == 1.5, "The other pane keeps its own zoom")
        WritingZoom.set(9, for: WritingZoom.parallelKey)
        precondition(WritingZoom.value(for: WritingZoom.parallelKey) == 2, "Zoom is capped")
        let firstPane = WritingScrollView(frame: .zero), secondPane = WritingScrollView(frame: .zero)
        secondPane.zoomKey = WritingZoom.parallelKey
        precondition(firstPane.zoomKey == WritingZoom.mainKey && secondPane.zoomKey == WritingZoom.parallelKey)
        WritingZoom.set(1, for: WritingZoom.mainKey); WritingZoom.set(1, for: WritingZoom.parallelKey)
        // Names and places stand out by color and glow, only where they occur
        func nameCard(_ title: String, _ kind: CardKind) -> IndexedCard {
            IndexedCard(url: URL(fileURLWithPath: "/p/\(title).md"), kind: kind, stem: title, title: title, subtitle: "", aliases: [], modified: nil)
        }
        let namer = NameHighlighter.build(from: [nameCard("Marren Vale", .character), nameCard("The Pier", .location)])
        let named = WritingTextView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        named.isRichText = false
        named.nameHighlighter = namer
        named.nameShimmer = true
        named.string = "Marren Vale walked to the Pier. marren said nothing.\n\nVale waited."
        named.decorate()
        let namedText = named.string as NSString
        let marrenAt = namedText.range(of: "Marren Vale").location, walkedAt = namedText.range(of: "walked").location
        let pierAt = namedText.range(of: "Pier").location, lowerAt = namedText.range(of: "marren said").location
        func attr(_ key: NSAttributedString.Key, _ at: Int) -> Any? { named.textStorage!.attribute(key, at: at, effectiveRange: nil) }
        // Dynamic colors are new objects each time, so compare what they resolve to.
        func rgb(_ value: Any?) -> String {
            var text = "none"
            NSAppearance(named: .darkAqua)!.performAsCurrentDrawingAppearance {
                if let color = (value as? NSColor)?.usingColorSpace(.sRGB) { text = String(format: "%.3f,%.3f,%.3f", color.redComponent, color.greenComponent, color.blueComponent) }
            }
            return text
        }
        precondition((rgb(attr(.foregroundColor, marrenAt)) == rgb(WritingTextView.nameColor(.character))), "A character's name takes the character color")
        precondition((rgb(attr(.foregroundColor, pierAt)) == rgb(WritingTextView.nameColor(.location))), "A place takes the location color")
        precondition(rgb(attr(.foregroundColor, walkedAt)) != rgb(WritingTextView.nameColor(.character)), "Ordinary words are untouched")
        precondition(rgb(attr(.foregroundColor, lowerAt)) != rgb(WritingTextView.nameColor(.character)), "A lowercase single word isn't a name")
        precondition(named.nameRanges.count == 3, "Marren Vale, the Pier, and Vale: \(named.nameRanges.count)")

        // A heading renamed along with its file: one undo step, and the caret stays with its words
        do {
            let page = WritingTextView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
            page.isRichText = false
            page.string = "# Tam\n\nTam waited."
            page.setSelectedRange(NSRange(location: 11, length: 6))
            page.change(NSRange(location: 2, length: 3), to: "Old Tom")
            precondition(page.string == "# Old Tom\n\nTam waited." && page.selectedRange() == NSRange(location: 15, length: 6), "Changed above the caret: \(page.string) \(page.selectedRange())")
            page.setSelectedRange(NSRange(location: 1, length: 0))
            page.change(NSRange(location: 2, length: 7), to: "Tam")
            precondition(page.string == "# Tam\n\nTam waited." && page.selectedRange().location == 1, "Changed below the caret")
        }

        // A page that isn't the window's document takes the File menu's Rename… itself; any other editor leaves it alone
        final class PageMenu: NSObject { @objc func renameDocument(_ sender: Any?) {} }
        let pageMenu = PageMenu()
        let renameItem = #selector(PageMenu.renameDocument(_:))
        precondition(named.supplementalTarget(forAction: renameItem, sender: nil) as? NSObject !== pageMenu && !named.responds(to: renameItem), "The draft leaves Rename… with its window")
        named.pageMenu = pageMenu
        precondition(named.supplementalTarget(forAction: renameItem, sender: nil) as? NSObject === pageMenu, "A World page renames itself")
        named.pageMenu = nil

        // Right-clicking a highlighted name offers to open its file or show its card; ordinary text doesn't
        let marrenCard = nameCard("Marren Vale", .character), pierCard = nameCard("The Pier", .location)
        named.nameCards = [marrenCard, pierCard]
        var openedURL: URL?, shownURL: URL?
        named.openNameFile = { openedURL = $0 }
        named.showNameCard = { shownURL = $0 }
        let nameWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled], backing: .buffered, defer: true)
        nameWindow.contentView = named
        func windowPoint(at index: Int) -> NSPoint {
            let glyph = named.layoutManager!.glyphIndexForCharacter(at: index)
            // The glyph's own small box, not lineFragmentRect (which spans the whole line it's on).
            var rect = named.layoutManager!.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: named.textContainer!)
            rect.origin.x += named.textContainerOrigin.x; rect.origin.y += named.textContainerOrigin.y
            return named.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
        }
        func rightClick(at index: Int) -> NSMenu {
            let event = NSEvent.mouseEvent(with: .rightMouseDown, location: windowPoint(at: index), modifierFlags: [], timestamp: 0,
                                           windowNumber: nameWindow.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            return named.menu(for: event)!
        }
        func perform(_ item: NSMenuItem?) { _ = (item?.target as? NSObject)?.perform(item?.action, with: item) }
        let nameMenu = rightClick(at: marrenAt)
        let openItem = nameMenu.items.first { $0.title.hasPrefix("Open") }
        let showItem = nameMenu.items.first { $0.title.hasPrefix("Show") }
        precondition(openItem != nil && showItem?.title == "Show Character Card", "A name offers Open and Show Card: \(nameMenu.items.map(\.title))")
        perform(openItem)
        perform(showItem)
        precondition(openedURL == marrenCard.url && shownURL == marrenCard.url, "Choosing them calls back with the card's file")
        let placeMenu = rightClick(at: pierAt)
        precondition(placeMenu.items.first { $0.title.hasPrefix("Show") }?.title == "Show Location Card", "A place offers its own kind")
        let plainMenu = rightClick(at: walkedAt)
        precondition(!plainMenu.items.contains { $0.title.hasPrefix("Open “") || $0.title.hasSuffix(" Card") }, "Ordinary text offers neither: \(plainMenu.items.map(\.title))")

        // Color only: the same colors; a kind can be switched off
        named.nameShimmer = false
        named.decorate()
        precondition(rgb(attr(.foregroundColor, marrenAt)) == rgb(WritingTextView.nameColor(.character)), "Color-only style keeps the colors")
        named.nameKinds = [.location]
        named.decorate()
        precondition(rgb(attr(.foregroundColor, marrenAt)) != rgb(WritingTextView.nameColor(.character)) && rgb(attr(.foregroundColor, pierAt)) == rgb(WritingTextView.nameColor(.location)), "Characters can be turned off while places stay")
        named.nameKinds = Set(CardKind.allCases)
        named.decorate()
        // A change of names restyles even though the text is the same
        named.nameHighlighter = NameHighlighter.build(from: [nameCard("Walked Far", .character)])
        named.decorate()
        precondition((rgb(attr(.foregroundColor, marrenAt)) != rgb(WritingTextView.nameColor(.character))), "Old names stop standing out when the cards change")
        // Off
        named.nameHighlighter = nil
        named.nameShimmer = true
        named.decorate()
        precondition(named.nameRanges.isEmpty, "Turned off, nothing is highlighted")
        // Every dark theme narrows toward its edges; light themes don't
        precondition(WritingTheme.all.filter(\.dark).allSatisfy { $0.edgeColor != nil }, "Dark themes have an edge shade")
        precondition(WritingTheme.all.filter { !$0.dark }.allSatisfy { $0.edgeColor == nil }, "Light themes don't")
        for theme in WritingTheme.all.filter(\.dark) {
            var paper = (0.0 as CGFloat), edge = (0.0 as CGFloat)
            paper = theme.background.usingColorSpace(.sRGB)!.brightnessComponent
            edge = NSColor(quillHex: theme.edge!)!.usingColorSpace(.sRGB)!.brightnessComponent
            precondition(edge < paper, "\(theme.name)'s edges are darker than its middle")
        }
        // Lists, quotes, headings, and smart typography in the editor itself
        let writer = WritingTextView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        writer.isRichText = false
        writer.string = "- one"
        writer.setSelectedRange(NSRange(location: 5, length: 0))
        writer.insertNewline(nil)
        precondition(writer.string == "- one\n- " && writer.selectedRange().location == 8, "Return continues a bullet: \(writer.string.debugDescription)")
        writer.insertNewline(nil)
        precondition(writer.string == "- one\n" && writer.selectedRange().location == 6, "Return on an empty bullet ends the list: \(writer.string.debugDescription)")
        writer.string = "1. a\n2. b"
        writer.setSelectedRange(NSRange(location: 9, length: 0))
        writer.insertTab(nil)
        precondition(writer.string == "1. a\n   1. b", "Tab indents a numbered item and starts a nested list at 1: \(writer.string.debugDescription)")
        writer.insertBacktab(nil)
        precondition(writer.string == "1. a\n2. b", "Shift-Tab brings it back and the list counts it again: \(writer.string.debugDescription)")
        writer.setSelectedRange(NSRange(location: 4, length: 0))
        writer.insertNewline(nil)
        precondition(writer.string == "1. a\n2. \n3. b" && writer.selectedRange().location == 8, "Return in the middle of a numbered list renumbers the rest: \(writer.string.debugDescription)")
        writer.string = "A line"
        writer.setSelectedRange(NSRange(location: 3, length: 0))
        writer.markHeading(nil)
        precondition(writer.string == "# A line", "Heading cycles on")
        writer.markBulletList(nil)
        precondition(writer.string == "- # A line" || writer.string.hasPrefix("- "), "Bulleted list command")
        writer.string = "Plain"
        writer.setSelectedRange(NSRange(location: 0, length: 5))
        writer.markStrikethrough(nil)
        precondition(writer.string == "~~Plain~~", "Strikethrough wraps")
        writer.string = "word"
        writer.setSelectedRange(NSRange(location: 0, length: 4))
        writer.markCode(nil)
        precondition(writer.string == "`word`", "Inline code wraps")
        writer.string = ""
        writer.setSelectedRange(NSRange(location: 0, length: 0))
        writer.markSceneBreak(nil)
        precondition(writer.string == "* * *\n\n", "Scene break: \(writer.string.debugDescription)")
        // Smart typography only when it is on
        writer.string = ""
        writer.insertText("\"", replacementRange: NSRange(location: NSNotFound, length: 0))
        precondition(writer.string == "\"", "Off by default")
        writer.smartTypography = true
        writer.string = ""
        writer.insertText("\"", replacementRange: NSRange(location: NSNotFound, length: 0))
        writer.insertText("H", replacementRange: NSRange(location: NSNotFound, length: 0))
        writer.insertText("\"", replacementRange: NSRange(location: NSNotFound, length: 0))
        precondition(writer.string == "“H”", "Curly quotes: \(writer.string)")
        writer.insertText("-", replacementRange: NSRange(location: NSNotFound, length: 0))
        writer.insertText("-", replacementRange: NSRange(location: NSNotFound, length: 0))
        precondition(writer.string == "“H”—", "Two hyphens make a dash: \(writer.string)")
        // Styling of scene breaks, notes, and marker dimming
        let styled = WritingTextView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        styled.isRichText = false
        styled.string = "Some **bold** words\n\n* * *\n\n<!-- note -->\n\n- [ ] task"
        styled.decorate()
        let styledText = styled.string as NSString
        func color(_ needle: String, offset: Int = 0) -> NSColor? { styled.textStorage!.attribute(.foregroundColor, at: styledText.range(of: needle).location + offset, effectiveRange: nil) as? NSColor }
        // Dimmed text is the theme's ink at the strength ThemePalette sets, so check-contrast.swift measures what is drawn.
        let ink = WritingTheme.named(styled.themeName).foreground
        let levels = ThemePalette.dimLevels(dark: WritingTheme.named(styled.themeName).dark, increasedContrast: false)
        precondition(color("* * *") == ink.withAlphaComponent(levels.marker), "A scene break is quiet")
        precondition(color("<!-- note -->") == ink.withAlphaComponent(levels.muted), "A comment is quiet")
        precondition(color("**bold", offset: 0) == ink.withAlphaComponent(levels.marker), "Markers are dimmed by default")
        styled.highContrast = true
        styled.decorate()
        let strong = ThemePalette.dimLevels(dark: WritingTheme.named(styled.themeName).dark, increasedContrast: true)
        precondition(color("**bold", offset: 0) == ink.withAlphaComponent(strong.marker) && strong.marker > levels.marker, "Increase Contrast dims markers less")
        precondition(color("<!-- note -->") == ink.withAlphaComponent(strong.muted), "…and notes too")
        styled.highContrast = false
        styled.decorate()
        precondition(color("**bold", offset: 0) == ink.withAlphaComponent(levels.marker), "Turning Increase Contrast off brings the default back")
        styled.dimMarkers = false
        styled.decorate()
        precondition(color("**bold", offset: 0) == ink, "…and markers stay normal when dimming is off")
        let taskFont = styled.textStorage!.attribute(.font, at: styledText.range(of: "[ ]").location, effectiveRange: nil) as? NSFont
        precondition(taskFont?.isFixedPitch == true, "A task checkbox is set in a fixed-width font")

        // Scrolling past the end, and keeping the line you're writing centered
        let scrollHost = WritingScrollView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        scrollHost.hasVerticalScroller = true
        scrollHost.contentView = RoomClipView()
        let roomy = WritingTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        roomy.isRichText = false
        roomy.isVerticallyResizable = true
        roomy.isHorizontallyResizable = false
        roomy.autoresizingMask = [.width]
        roomy.textContainer?.widthTracksTextView = true
        roomy.textContainer?.containerSize = NSSize(width: 700, height: CGFloat.greatestFiniteMagnitude)
        roomy.minSize = .zero
        roomy.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        scrollHost.documentView = roomy
        roomy.string = (0..<120).map { "Line \($0) of a long chapter that keeps going." }.joined(separator: "\n\n")
        roomy.layoutManager!.ensureLayout(for: roomy.textContainer!)
        roomy.sizeToFit()
        let roomClip = scrollHost.contentView as! RoomClipView
        func scrollTo(_ y: CGFloat) { roomClip.scroll(to: roomClip.constrainBoundsRect(NSRect(x: 0, y: y, width: 800, height: 600)).origin) }
        let plainHeight = roomClip.documentRect.height
        precondition(plainHeight > 1500, "The test document is longer than the window (\(plainHeight))")
        scrollTo(1_000_000)
        let plainBottom = roomClip.bounds.origin.y
        precondition(abs(plainBottom - (plainHeight - 600)) < 2, "Standard scrolling stops at the last line")
        roomy.typewriterMode = "room"
        roomy.updateScrollRoom()
        precondition(roomClip.bottomRoom == 276 && roomClip.documentRect.height == plainHeight + 276, "Half a window of room appears below the text")
        scrollTo(1_000_000)
        precondition(roomClip.bounds.origin.y > plainBottom + 250, "You can scroll well past the last line")
        roomy.typewriterMode = "off"
        roomy.updateScrollRoom()
        precondition(roomClip.bottomRoom == 0, "Turning it off takes the room away")
        // Centering brings the line you're writing to the middle from anywhere on the page, without jumping
        let centerWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: true)
        centerWindow.contentView = scrollHost
        precondition(centerWindow.makeFirstResponder(roomy), "The editor can take focus")
        func caretMid(at location: Int) -> CGFloat {
            let glyph = roomy.layoutManager!.glyphIndexForCharacter(at: min(location, roomy.layoutManager!.numberOfGlyphs - 1))
            return roomy.layoutManager!.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).midY + roomy.textContainerOrigin.y
        }
        roomy.typewriterMode = "center"
        roomy.updateScrollRoom()
        precondition(roomClip.topRoom == 0 && roomClip.bottomRoom == 276, "Center mode makes room below only")
        // Near the top of the page nothing slides: typing on the first lines leaves the page where it is
        scrollTo(-1_000_000)
        precondition(roomClip.bounds.origin.y == 0, "The page can't be scrolled down past its first line")
        for line in [0, 3, 6] {
            let at = line == 0 ? 0 : (roomy.string as NSString).range(of: "Line \(line) ").location
            roomy.setSelectedRange(NSRange(location: at, length: 0))
            roomy.centerCaretIfNeeded(animated: false)
            precondition(roomClip.bounds.origin.y == 0, "A caret near the top doesn't move the page (line \(line): \(roomClip.bounds.origin.y))")
        }
        // From the middle of the document
        let midPoint = (roomy.string as NSString).range(of: "Line 60 ").location
        roomy.setSelectedRange(NSRange(location: midPoint, length: 0))
        roomy.centerCaretIfNeeded(animated: false)
        precondition(abs(roomClip.bounds.midY - caretMid(at: midPoint)) < 4, "Wherever you clicked, that's the line that centers")
        // Typing on the same line doesn't move the page at all
        let restingY = roomClip.bounds.origin.y
        roomy.setSelectedRange(NSRange(location: midPoint + 3, length: 0))
        roomy.centerCaretIfNeeded(animated: false)
        precondition(roomClip.bounds.origin.y == restingY, "No jitter while you stay on a line")
        // A page that has only been laid out near the top (as after an edit) still centers a line far below it
        let lazy = "Line 90 "
        roomy.string = (0..<120).map { "Line \($0) of a long chapter that keeps going." }.joined(separator: "\n\n")
        roomy.setSelectedRange(NSRange(location: (roomy.string as NSString).range(of: lazy).location, length: 0))
        roomy.centerCaretIfNeeded(animated: false)
        let lazyAt = (roomy.string as NSString).range(of: lazy).location
        precondition(abs(roomClip.bounds.midY - caretMid(at: lazyAt)) < 4, "Centering doesn't clamp to a half-laid-out page: \(roomClip.bounds.midY) vs \(caretMid(at: lazyAt))")
        // And to the very end
        roomy.setSelectedRange(NSRange(location: (roomy.string as NSString).length, length: 0))
        roomy.centerCaretIfNeeded(animated: false)
        precondition(abs(roomClip.bounds.midY - caretMid(at: (roomy.string as NSString).length)) < 4, "The last line sits in the middle too")
        // Opening another file replaces the whole text, which leaves the caret at its end for a moment. With the editor
        // following the caret the way the app's delegate does, the page must not slide off to the end of the new file.
        final class CaretFollower: NSObject, NSTextViewDelegate {
            func textViewDidChangeSelection(_ notification: Notification) { (notification.object as? WritingTextView)?.centerCaretIfNeeded() }
        }
        func settle() { RunLoop.current.run(until: Date().addingTimeInterval(0.7)) }
        let follower = CaretFollower(), delegateBefore = roomy.delegate
        let nextFile = (0..<150).map { "Paragraph \($0) of the next chapter, which is a long one." }.joined(separator: "\n\n")
        roomy.setSelectedRange(NSRange(location: 0, length: 0))
        scrollTo(-1_000_000)
        roomy.delegate = follower
        roomy.string = nextFile + "\n\nThe old way."
        roomy.setSelectedRange(NSRange(location: 0, length: 0))
        settle()
        let chased = roomClip.bounds.origin.y
        scrollTo(-1_000_000)
        roomy.replaceText(nextFile, caret: 0)
        settle()
        precondition(roomClip.bounds.origin.y == 0 && roomy.selectedRange().location == 0, "A newly opened file stays at its top, caret at the start: \(roomClip.bounds.origin.y)")
        print("  (replacing the text the old way left the page at \(chased))")
        roomy.replaceText(nextFile, caret: 400)
        settle()
        precondition(roomClip.bounds.origin.y == 0 && roomy.selectedRange().location == 400, "A change made outside the editor keeps the caret and the page where they were")
        roomy.delegate = delegateBefore
        // Room mode gives space but never moves the page by itself
        roomy.typewriterMode = "room"
        roomy.updateScrollRoom()
        precondition(roomClip.topRoom == 0 && roomClip.bottomRoom == 276, "Room mode is bottom only")
        scrollTo(0)
        roomy.setSelectedRange(NSRange(location: midPoint, length: 0))
        roomy.centerCaretIfNeeded(animated: false)
        precondition(roomClip.bounds.origin.y == 0, "Only \"center\" mode moves the page by itself")
        // Clicks and pointer scrolling never re-center; typing and keys do
        let click = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0)
        precondition(WritingTextView.isPointerDriven(click) && !WritingTextView.isPointerDriven(key) && !WritingTextView.isPointerDriven(nil))

        // Pinch zoom follows the fingers on a picture of the page and restyles once, when they lift, keeping the line
        // under the pointer under it.
        let zoomKey = "quillCheckPinchZoom"
        UserDefaults.standard.removeObject(forKey: zoomKey)
        let pinchHost = WritingScrollView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        pinchHost.zoomKey = zoomKey
        pinchHost.contentView = RoomClipView()
        let pinched = WritingTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        pinched.isRichText = false
        pinched.isVerticallyResizable = true
        pinched.isHorizontallyResizable = false
        pinched.autoresizingMask = [.width]
        pinched.textContainer?.widthTracksTextView = true
        pinched.textContainer?.containerSize = NSSize(width: 700, height: CGFloat.greatestFiniteMagnitude)
        pinched.minSize = .zero
        pinched.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        pinchHost.documentView = pinched
        let pinchWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: true)
        pinchWindow.contentView = pinchHost
        pinched.string = (0..<150).map { "Paragraph \($0), which runs on long enough to wrap onto a second line of the page at most sizes." }.joined(separator: "\n\n")
        // What NativeEditor.updateNSView does when the zoom setting changes.
        func applyPinchZoom() {
            let zoom = WritingZoom.value(for: zoomKey)
            pinched.bodySize = 19 * zoom
            pinched.pageWidth = 600 * zoom
            pinched.updatePageMargins()
            pinched.decorate()
            pinchHost.zoomDidApply(zoom)
        }
        applyPinchZoom()
        let pinchClip = pinchHost.contentView
        pinchClip.scroll(to: pinchClip.constrainBoundsRect(NSRect(x: 0, y: 4000, width: 800, height: 600)).origin)
        pinchHost.reflectScrolledClipView(pinchClip)
        let pointer = pinchClip.convert(NSPoint(x: 300, y: pinchClip.bounds.minY + 230), to: nil)
        func characterUnderPointer() -> Int {
            let inText = pinched.convert(pointer, from: nil)
            let glyph = pinched.layoutManager!.glyphIndex(for: NSPoint(x: inText.x - pinched.textContainerOrigin.x, y: inText.y - pinched.textContainerOrigin.y), in: pinched.textContainer!)
            return pinched.layoutManager!.characterIndexForGlyph(at: glyph)
        }
        func paragraph(of index: Int) -> String { (pinched.string as NSString).substring(with: (pinched.string as NSString).paragraphRange(for: NSRange(location: index, length: 0))) }
        let underBefore = characterUnderPointer()
        let passesBeforePinch = pinched.style.fullPasses
        pinchHost.pinch(phase: .began, magnification: 0.1, at: pointer)
        for _ in 0..<20 { pinchHost.pinch(phase: .changed, magnification: 0.02, at: pointer) }
        precondition(pinched.style.fullPasses == passesBeforePinch && WritingZoom.value(for: zoomKey) == 1, "Nothing is restyled or zoomed while the fingers move")
        precondition(pinchHost.isPinching && pinchClip.alphaValue == 0, "A picture of the page stands in for it during the pinch")
        pinchHost.pinch(phase: .ended, magnification: 0, at: pointer)
        let pinchedZoom = WritingZoom.value(for: zoomKey)
        precondition(abs(pinchedZoom - 1.1 * pow(1.02, 20)) < 0.0001, "The pinch commits the zoom it showed (\(pinchedZoom))")
        applyPinchZoom()
        precondition(pinched.style.fullPasses == passesBeforePinch + 1, "One restyle when the fingers lift")
        precondition(!pinchHost.isPinching && pinchClip.alphaValue == 1, "The page comes back once it has the new zoom")
        precondition(paragraph(of: characterUnderPointer()) == paragraph(of: underBefore), "The text under the pointer stays under it")
        // Pinching past the limits stops at them, and a pinch that ends where it started changes nothing.
        pinchHost.pinch(phase: .began, magnification: 4, at: pointer)
        pinchHost.pinch(phase: .ended, magnification: 0, at: pointer)
        precondition(WritingZoom.value(for: zoomKey) == 2, "Zoom stops at 200%")
        applyPinchZoom()
        let passesAtLimit = pinched.style.fullPasses
        pinchHost.pinch(phase: .began, magnification: 0.2, at: pointer)
        pinchHost.pinch(phase: .ended, magnification: 0, at: pointer)
        precondition(pinched.style.fullPasses == passesAtLimit && !pinchHost.isPinching && pinchClip.alphaValue == 1, "A pinch that can't zoom further leaves the page as it was")
        // A device that sends no gesture phases zooms step by step.
        pinchHost.pinch(phase: [], magnification: -0.5, at: pointer)
        precondition(WritingZoom.value(for: zoomKey) == 1 && !pinchHost.isPinching)
        UserDefaults.standard.removeObject(forKey: zoomKey)

        // Releasing the open document so its file can be trashed: the document becomes blank and untitled.
        let document = NSDocument()
        let releasedFile = FileManager.default.temporaryDirectory.appendingPathComponent("quill-release-\(UUID()).md")
        document.fileURL = releasedFile
        let releasing = EditorCommands()
        var loaded: [(String, URL?)] = []
        releasing.loadText = { loaded.append(($0, $1)) }
        SingleDocumentCoordinator.shared.detach(document, using: releasing)
        precondition(document.fileURL == nil, "The file is released before anything else happens")
        precondition(loaded.count == 1 && loaded[0].0 == "" && loaded[0].1 == nil, "The page is emptied and untitled")
        checkSwitchedDocumentFollowsItsFile()
        checkHandingTextToDocumentKeepsUndo()
        checkUndoSteps()
        // Regression: the shared color panel must never mutate plain Markdown or
        // issue text-change notifications while SwiftUI lays out its color wells.
        let beforeColor = editor.attributedString()
        let selectionBeforeColor = editor.selectedRange()
        editor.changeColor(nil)
        precondition(editor.attributedString().isEqual(to: beforeColor))
        precondition(editor.selectedRange() == selectionBeforeColor)
        precondition(NSColor(white: 0.5, alpha: 1).quillHex == "#7F7F7F")
        precondition(NSColor(srgbRed: 1.2, green: -0.1, blue: 0.5, alpha: 1).quillHex == "#FF007F")
        let unchanged = editor.string
        editor.bodyFontFamily = "Helvetica"
        editor.lineSpacingRatio = 0.5
        editor.decorate()
        let chosenFont = editor.textStorage!.attribute(.font, at: 1, effectiveRange: nil) as! NSFont
        precondition(chosenFont.familyName == "Helvetica")
        precondition(editor.string == unchanged)
        editor.themeName = "parchment"
        editor.decorate()
        precondition((editor.textStorage!.attribute(.foregroundColor, at: 1, effectiveRange: nil) as? NSColor) == WritingTheme.named("parchment").foreground)
        precondition(editor.string == unchanged)
        editor.bodySize = 30
        editor.decorate()
        precondition(editor.string == unchanged, "Zoom must not change saved Markdown")
        precondition(FocusParagraph.range(in: "One\nsoft\n\nTwo", caret: 5) == NSRange(location: 0, length: 9))
        precondition(FocusParagraph.range(in: "One\n\n", caret: 5) == NSRange(location: 5, length: 0))
        precondition(FocusParagraph.range(in: "", caret: 0) == NSRange(location: 0, length: 0))
        checkWheelZoom()
        checkNotebook()
        print("Passed: focus tracking/clearing, font switching, soft-line paragraphs, pinch zoom; native fonts, source preservation, centered margins, bold insertion/exit/toggle, italic newline exit, Unicode selections, Command-wheel zoom, a switched-to file followed through renames and moves.")
    }

    /// Notebook mode rests every line on a rule, whatever is on it, and leaves the text and the plain page as they were.
    @MainActor static func checkNotebook() {
        let text = "# A long chapter heading\n\nPlain words, **bold** ones, *leaning* ones, and `code`.\n\n" + String(repeating: "Enough words to wrap across several lines of the page. ", count: 12) + "\n\n## Another 🕯 heading\n\n- a list\n"
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
        let room = RoomClipView()
        scroll.contentView = room
        let page = WritingTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
        page.isRichText = false
        page.isVerticallyResizable = true
        page.textContainer?.widthTracksTextView = true
        scroll.documentView = page
        page.string = text
        page.updatePageMargins()
        page.decorate()
        let layout = page.layoutManager!, container = page.textContainer!
        func lines() -> [(rect: NSRect, baseline: CGFloat)] {
            layout.ensureLayout(for: container)
            var found: [(NSRect, CGFloat)] = []
            layout.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: layout.numberOfGlyphs)) { rect, _, _, glyphs, _ in
                found.append((rect, layout.location(forGlyphAt: glyphs.location).y))
            }
            return found
        }
        let plain = lines().map(\.rect), documentRect = room.documentRect
        page.updateNotebookRules()
        precondition(page.notebookRules == nil, "A plain page has no rules")

        for (family, size) in [("Charter", 19.0), ("Bradley Hand", 19), ("Menlo", 27.3)] {
            page.notebook = true
            page.bodyFontFamily = family
            page.bodySize = size
            page.decorate()
            page.updateNotebookRules()
            let ruled = page.notebookPage!
            var down = 0
            for (index, line) in lines().enumerated() {
                let tall = Int((line.rect.height / CGFloat(ruled.pitch)).rounded())
                precondition(line.rect.height == CGFloat(Double(tall) * ruled.pitch) && line.rect.minY == CGFloat(Double(down) * ruled.pitch), "Line \(index) in \(family) sits on the grid: \(line.rect), pitch \(ruled.pitch)")
                precondition(abs(line.baseline - CGFloat(ruled.baseline(lines: tall))) < 0.01, "Line \(index) in \(family) rests on its rule: \(line.baseline), not \(ruled.baseline(lines: tall))")
                down += tall
            }
            precondition(down - lines().count == 1 || down - lines().count == 2, "Only headings take two ruled lines: \(down) for \(lines().count) lines in \(family)")
            let title = page.textStorage!.attribute(.font, at: 2, effectiveRange: nil) as! NSFont
            precondition(abs(title.pointSize - CGFloat(size + 9)) < 0.01, "A title is as large as on a plain page: \(title.pointSize)")
            let last = layout.extraLineFragmentRect
            precondition(abs(last.height - CGFloat(ruled.pitch)) < 0.01, "The empty last line is as tall as the rest: \(last), pitch \(ruled.pitch)")
        }
        let leaning = (text as NSString).range(of: "leaning").location
        page.bodyFontFamily = "Bradley Hand"
        page.decorate()
        let handwritten = page.textStorage!.attributes(at: leaning, effectiveRange: nil)
        precondition((handwritten[.font] as! NSFont).fontDescriptor.symbolicTraits.contains(.italic) || handwritten[.obliqueness] != nil, "Italics show in a font without an italic")
        let strong = (text as NSString).range(of: "bold").location, plainWord = (text as NSString).range(of: "Plain").location
        let boldFont = page.textStorage!.attribute(.font, at: strong, effectiveRange: nil) as! NSFont, bodyFace = page.textStorage!.attribute(.font, at: plainWord, effectiveRange: nil) as! NSFont
        precondition(boldFont.fontName != bodyFace.fontName || page.textStorage!.attribute(.strokeWidth, at: strong, effectiveRange: nil) != nil, "Bold shows in a font with one weight")
        precondition(page.textStorage!.attribute(.strokeWidth, at: plainWord, effectiveRange: nil) == nil, "Only bold words are thickened")

        let rules = page.notebookRules!
        precondition(rules.superview === room && room.subviews.firstIndex(of: rules)! < room.subviews.firstIndex(of: page)!, "The rules are under the text")
        precondition(rules.hitTest(NSPoint(x: 50, y: 50)) == nil, "Clicks go through to the page")
        for y in [0.0, 40, 700, 0] {
            room.setBoundsOrigin(NSPoint(x: 0, y: y))
            page.updateNotebookRules()
            precondition(rules.frame.minY <= room.bounds.minY && rules.frame.maxY >= room.bounds.maxY, "The visible page is ruled wherever it is scrolled")
        }
        precondition(page.string == text, "The text is untouched")

        page.notebook = false
        page.bodyFontFamily = "Charter"
        page.bodySize = 19
        page.decorate()
        page.updateNotebookRules()
        precondition(lines().map(\.rect) == plain && page.notebookRules == nil && rules.superview == nil, "Turned off, the page is as it was")
        page.sizeToFit()
        precondition(room.documentRect.width == documentRect.width, "The rules never change how far the page scrolls")
    }

    /// A SwiftUI document registers an undo step whenever its text is set. Typing is already on the text view's undo stack,
    /// so handing it over must not add a second step; undoing that one broke undo for the window (and with it, list
    /// renumbering, which waits while an undo runs). A change from outside the editor clears the text view's old steps.
    @MainActor static func checkHandingTextToDocumentKeepsUndo() {
        let undo = UndoManager()
        undo.groupsByEvent = false
        var model = "Start."
        var registeredByDocument = 0
        let binding = Binding<String>(get: { model }, set: { value in
            model = value
            if undo.isUndoRegistrationEnabled { registeredByDocument += 1 }
        })
        let host = NativeEditor(text: binding, review: false, words: "", fontSize: 19, pageWidth: 680, commands: EditorCommands(), documentUndoManager: undo)
        let coordinator = host.makeCoordinator()
        let typing = WritingTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        typing.isRichText = false
        typing.allowsUndo = true
        typing.delegate = coordinator
        typing.string = model
        coordinator.attach(typing, text: model)
        typing.setSelectedRange(NSRange(location: 6, length: 0))
        undo.beginUndoGrouping()
        typing.insertText(" More.", replacementRange: NSRange(location: NSNotFound, length: 0))
        undo.endUndoGrouping()
        typing.breakUndoCoalescing()
        precondition(undo.canUndo, "Typing is on the undo stack")
        coordinator.flush()
        precondition(model == "Start. More.", "Typing reaches the document: \(model)")
        precondition(registeredByDocument == 0, "Handing typing to the document adds no undo step of its own")
        undo.undo()
        precondition(typing.string == "Start.", "One undo takes the typing back: \(typing.string.debugDescription)")
        precondition(!undo.isUndoing, "Undo finishes")

        // A change from outside (a scene tag, a card field) replaces the text and starts the history again.
        model = "Start. Tagged."
        coordinator.syncFromBinding(typing)
        precondition(typing.string == "Start. Tagged.", "The outside change reaches the editor")
        precondition(!undo.canUndo && !undo.canRedo, "The text view's old steps, which no longer fit, are cleared")
    }

    /// One ⌘Z never takes back more than a stretch of typing: a pause, a new paragraph, or moving the caret starts a new step.
    @MainActor static func checkUndoSteps() {
        let undo = UndoManager()
        undo.groupsByEvent = false
        var model = ""
        let binding = Binding<String>(get: { model }, set: { model = $0 })
        let host = NativeEditor(text: binding, review: false, words: "", fontSize: 19, pageWidth: 680, commands: EditorCommands(), documentUndoManager: undo)
        let coordinator = host.makeCoordinator()
        let typing = WritingTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        typing.isRichText = false
        typing.allowsUndo = true
        typing.delegate = coordinator
        coordinator.attach(typing, text: "")
        func type(_ words: String) {
            undo.beginUndoGrouping()
            typing.insertText(words, replacementRange: NSRange(location: NSNotFound, length: 0))
            undo.endUndoGrouping()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        func reset() {
            typing.string = ""
            undo.removeAllActions()
            RunLoop.main.run(until: Date().addingTimeInterval(WritingTextView.undoPause + 0.1))
        }

        reset()
        type("One")
        typing.setSelectedRange(NSRange(location: 0, length: 0))
        typing.setSelectedRange(NSRange(location: 3, length: 0))
        type(" two")
        undo.undo()
        precondition(typing.string == "One", "Moving the caret starts a new undo step: \(typing.string.debugDescription)")

        reset()
        type("Alpha")
        RunLoop.main.run(until: Date().addingTimeInterval(WritingTextView.undoPause + 0.1))
        type(" beta")
        undo.undo()
        precondition(typing.string == "Alpha", "A pause starts a new undo step: \(typing.string.debugDescription)")

        reset()
        type("First paragraph.")
        undo.beginUndoGrouping()
        typing.insertNewline(nil)
        typing.insertText("Second", replacementRange: NSRange(location: NSNotFound, length: 0))
        undo.endUndoGrouping()
        undo.undo()
        precondition(typing.string == "First paragraph.", "A new paragraph starts a new undo step: \(typing.string.debugDescription)")
        undo.undo()
        precondition(typing.string == "", "…and the paragraph before it is its own step: \(typing.string.debugDescription)")
    }

    /// Switching files reuses the open document. Renaming or moving the file it switched to must carry it along (not
    /// leave it pointing at nothing), and moving the file it had before must not drag it back to that one.
    @MainActor static func checkSwitchedDocumentFollowsItsFile() {
        final class Page: NSDocument {
            override func read(from data: Data, ofType typeName: String) throws {}
            override func data(ofType typeName: String) throws -> Data { Data() }
        }
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.6)) }
        /// Waits for macOS to report a move to the open document. A busy CI runner can take longer than any fixed pause.
        func waitFor(_ condition: () -> Bool, timeout: TimeInterval = 5) -> Bool {
            let deadline = Date().addingTimeInterval(timeout)
            while !condition() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            return condition()
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("quill-follow-\(UUID())")
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func file(_ name: String) -> URL {
            let url = folder.appendingPathComponent(name)
            try! Data("\(name)\n".utf8).write(to: url)
            return url
        }
        func name(_ document: NSDocument) -> String { document.fileURL?.lastPathComponent ?? "nil" }
        let first = file("Chapter 1.md"), second = file("Chapter 2.md")
        let page = try! Page(contentsOf: first, ofType: "net.daringfireball.markdown")
        NSDocumentController.shared.addDocument(page)
        defer { page.close() }
        settle()
        SingleDocumentCoordinator.repoint(page, to: second)
        settle()
        page.updateChangeCount(.changeDone)
        try! FolderMove.coordinatedMove(from: second, to: folder.appendingPathComponent("The Harbor.md"))
        // At once, not when macOS gets round to it: waiting for the document here is what used to freeze the app.
        precondition(name(page) == "The Harbor.md", "Renamed in Sable, followed: \(name(page))")
        precondition(page.isDocumentEdited, "Unsaved words are still unsaved, not lost or written somewhere")
        precondition(NSFileCoordinator.filePresenters.filter { $0 === page }.count == 1, "Back in macOS's file tracking, once")
        let taken = file("Taken.md"), harbor = folder.appendingPathComponent("The Harbor.md")
        do { try FolderMove.coordinatedMove(from: harbor, to: taken); preconditionFailure("Never replaces a file") } catch {}
        precondition(name(page) == "The Harbor.md" && NSFileCoordinator.filePresenters.contains { $0 === page }, "A refused move changes nothing")
        let acts = folder.appendingPathComponent("Acts", isDirectory: true), parts = folder.appendingPathComponent("Parts", isDirectory: true)
        try! FileManager.default.createDirectory(at: acts, withIntermediateDirectories: true)
        try! FolderMove.coordinatedMove(from: harbor, to: acts.appendingPathComponent("The Harbor.md"))
        try! FolderMove.coordinatedMove(from: acts, to: parts)
        precondition(page.fileURL?.deletingLastPathComponent().lastPathComponent == "Parts" && name(page) == "The Harbor.md", "Its folder renamed, followed: \(page.fileURL?.path ?? "nil")")
        try! FolderMove.coordinatedMove(from: parts.appendingPathComponent("The Harbor.md"), to: harbor)
        page.updateChangeCount(.changeCleared)
        try! FolderMove.coordinatedMove(from: first, to: folder.appendingPathComponent("Old Chapter 1.md"))
        settle()
        precondition(name(page) == "The Harbor.md", "The previous file moving leaves it alone: \(name(page))")
        let drafts = folder.appendingPathComponent("Drafts", isDirectory: true)
        try! FileManager.default.createDirectory(at: drafts, withIntermediateDirectories: true)
        try! FileManager.default.moveItem(at: folder.appendingPathComponent("The Harbor.md"), to: drafts.appendingPathComponent("The Harbor.md"))
        precondition(waitFor { page.fileURL?.deletingLastPathComponent().lastPathComponent == "Drafts" }, "Moved without coordination (like Finder), followed: \(page.fileURL?.path ?? "nil")")
    }

    /// Real wheel events through `WritingScrollView`: Command zooms its own surface a notch at a time, a fast spin is
    /// applied together, and neither a plain wheel nor a Command-scroll on a trackpad zooms.
    @MainActor static func checkWheelZoom() {
        let key = "checkWheelZoom"
        UserDefaults.standard.set(1.0, forKey: key)
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let scroll = WritingScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        scroll.zoomKey = key
        scroll.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 4000))
        func wheel(_ amount: Int32, command: Bool, units: CGScrollEventUnit = .line) -> NSEvent {
            let event = CGEvent(scrollWheelEvent2Source: nil, units: units, wheelCount: 1, wheel1: amount, wheel2: 0, wheel3: 0)!
            event.flags = command ? .maskCommand : []
            if units == .pixel { event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1) }
            event.timestamp = CGEventTimestamp(ProcessInfo.processInfo.systemUptime * 1_000_000_000)
            return NSEvent(cgEvent: event)!
        }
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(ZoomSteps.commitInterval + 0.1)) }
        let zoom = { WritingZoom.value(for: key) }
        let away = wheel(1, command: true)
        precondition(!away.hasPreciseScrollingDeltas)
        let inward = ZoomSteps.notches(deltaY: away.scrollingDeltaY, directionInverted: away.isDirectionInvertedFromDevice) > 0
        let zoomIn = { wheel(inward ? 1 : -1, command: true) }, zoomOut = { wheel(inward ? -1 : 1, command: true) }
        scroll.scrollWheel(with: zoomIn())
        precondition(abs(zoom() - 1.05) < 1e-9, "The first Command-wheel notch zooms at once: \(zoom())")
        for _ in 0..<3 { scroll.scrollWheel(with: zoomIn()) }
        precondition(abs(zoom() - 1.05) < 1e-9, "Notches right after are gathered, not applied one by one")
        settle()
        precondition(abs(zoom() - 1.2) < 1e-9, "…and applied together shortly after: \(zoom())")
        settle()
        for _ in 0..<4 { scroll.scrollWheel(with: zoomOut()) }
        settle()
        precondition(abs(zoom() - 1) < 1e-9, "The other way zooms back: \(zoom())")
        UserDefaults.standard.set(1.95, forKey: key)
        settle()
        for _ in 0..<5 { scroll.scrollWheel(with: zoomIn()) }
        settle()
        precondition(zoom() == 2, "Zoom stops at the top")
        scroll.scrollWheel(with: wheel(-3, command: false))
        let trackpad = wheel(-40, command: true, units: .pixel)
        precondition(trackpad.hasPreciseScrollingDeltas)
        scroll.scrollWheel(with: trackpad)
        settle()
        precondition(zoom() == 2, "A plain wheel and a Command-scroll on a trackpad don't zoom")
    }
}
