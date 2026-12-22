import CSableWin
import Foundation

/// Drives the real window with the messages a keyboard sends, so CI can check the editor without a person at it.
/// Run with `Sable.exe --self-test <report file>`.
final class SelfTest {
    private let app: App
    private let reportPath: String
    private var lines: [String] = []
    private var failures = 0
    private var folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("sable-self-test-\(UUID().uuidString)")

    init(app: App, reportPath: String) { (self.app, self.reportPath) = (app, reportPath) }

    func run() -> Bool {
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        styling()
        undo()
        lists()
        counting()
        cursor()
        emphasis()
        zoom()
        room()
        files()
        commands()
        look()
        focus()
        fading()
        backdrop()
        find()
        reading()
        toolbar()
        settingsWindow()
        scrolling()
        remembering()
        speed()
        note(failures == 0 ? "All checks passed." : "\(failures) checks FAILED.")
        try? lines.joined(separator: "\n").write(toFile: reportPath, atomically: true, encoding: .utf8)
        return failures == 0
    }

    private func note(_ line: String) {
        lines.append(line)
        print(line)
    }
    private func check(_ passed: Bool, _ what: String) {
        note("\(passed ? "ok  " : "FAIL") \(what)")
        if !passed { failures += 1 }
    }
    private func type(_ text: String) {
        for unit in text.utf16 { unit == 10 ? sable_press_return() : sable_type(unit) }
    }
    private func load(_ text: String) { app.editor.load(text.replacingOccurrences(of: "\n", with: "\r")) }
    private var text: String { app.editor.editorText.replacingOccurrences(of: "\r", with: "\n") }
    private func format(at position: Int) -> SableFormat {
        var format = SableFormat()
        sable_read_format(Int32(position), &format)
        return format
    }

    private func styling() {
        load("")
        type("A *b* **c**\n# D")
        check(text == "A *b* **c**\n# D", "typed text arrives whole")
        check(format(at: 3).italic == 1 && format(at: 0).italic == 0, "typing *b* makes it italic")
        check(format(at: 8).bold == 1, "typing **c** makes it bold")
        check(format(at: 14).size > format(at: 0).size, "a heading is larger")

        // Restyling only the lines around each edit must look the same as styling everything from scratch.
        randomEdits()
        app.editor.focusing = true
        randomEdits()
        Editor.fadesGradually = false
        randomEdits()
        Editor.fadesGradually = true
        app.editor.focusing = false
    }

    private func randomEdits() {
        load(sampleText)
        var seed: UInt64 = 7
        func random(_ below: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 33) % UInt64(below))
        }
        let pieces = ["a", " ", "*", "**", "_", "`", "```\n", "> ", "# ", "\n", "- ", "<!--", "-->", "---\n", "🌙", "[x](y)", "~~"]
        var mismatches = 0
        let regions = app.editor.regionPasses
        for step in 1...300 {
            let length = Int(sable_text_length())
            let start = random(length + 1), end = min(length, start + (random(3) == 0 ? random(12) : 0))
            withUTF16(pieces[random(pieces.count)].replacingOccurrences(of: "\n", with: "\r")) { sable_replace(Int32(start), Int32(end), $0, $1) }
            app.changed()
            app.editor.edited()
            guard step % 20 == 0 else { continue }
            let shown = (0..<Int(sable_text_length())).map(format(at:))
            app.editor.restyleAll()
            let fresh = (0..<shown.count).map(format(at:))
            let wrong = shown.indices.filter { !Editor.same(shown[$0], fresh[$0]) }
            mismatches += wrong.count
            if let first = wrong.first, let last = wrong.last {
                func brief(_ looks: [SableFormat], _ index: Int) -> String { "\(String(looks[index].color, radix: 16)) \(looks[index].size)" }
                note("  step \(step): \(wrong.count) of \(shown.count) differ, from \(first) (\(brief(shown, first)), fresh \(brief(fresh, first))) to \(last) (\(brief(shown, last)), fresh \(brief(fresh, last)))")
                let before = app.editor.fadeReport
                app.editor.fade()
                note("  \(before)\n  again: \(app.editor.fadeReport)")
            }
        }
        check(mismatches == 0, "300 random edits\(app.editor.focusing ? " with paragraph focus" : "") look the same as a fresh styling (\(mismatches) characters differ)")
        check(app.editor.regionPasses > regions, "most edits restyle only nearby lines (\(app.editor.regionPasses - regions) of 300)")
    }

    private func undo() {
        load("Start.")
        sable_select(6, 6)
        type(" *one*")
        sable_end_undo_step()
        type(" two")
        app.editor.step(redo: false)
        check(text == "Start. *one*", "one undo takes back one step, not the styling (\(text.debugDescription))")
        var steps = 0
        while sable_can_undo() != 0, steps < 50 { app.editor.step(redo: false); steps += 1 }
        check(text == "Start.", "undoing everything gives back the original (\(steps) more steps)")
    }

    private func lists() {
        load("- [x] one")
        sable_select(9, 9)
        type("\ntwo\n\n")
        check(text == "- [x] one\n- [ ] two\n", "Return continues a list, and ends it on an empty item (\(text.debugDescription))")
        load("1. one")
        sable_select(6, 6)
        type("\ntwo")
        check(text == "1. one\n2. two", "a numbered list counts on")
    }

    private func counting() {
        load("1. one\n2. two\n3. three\n4. four\n\nAfter.")
        sable_select(7, 14)
        sable_press_delete()
        check(text == "1. one\n2. three\n3. four\n\nAfter.", "deleting a numbered line counts the rest again (\(text.debugDescription))")
        app.editor.step(redo: false)
        check(text == "1. one\n2. two\n3. three\n4. four\n\nAfter.", "one undo brings back the line and its numbers (\(text.debugDescription))")
        app.editor.step(redo: true)
        check(text == "1. one\n2. three\n3. four\n\nAfter.", "one redo takes them away again (\(text.debugDescription))")
        load("1. one\n2. two\n3. three")
        sable_select(6, 6)
        type("\nnew")
        check(text == "1. one\n2. new\n3. two\n4. three", "a line added in the middle moves the others down (\(text.debugDescription))")
        load("---\n1. a\n3. b\n---\n\n```\n1. a\n3. b\n```\n")
        let left = text
        sable_select(8, 8)
        type("x")
        sable_select(28, 28)
        type("x")
        check(text.count == left.count + 2 && text.components(separatedBy: "3. b").count == 3, "front matter and code keep the numbers they have (\(text.debugDescription))")
    }

    private func cursor() {
        func drawn() -> (off: Int32, height: Int32) {
            var off: Int32 = 0, height: Int32 = 0
            sable_read_cursor(&off, &height)
            return (abs(off), height)
        }
        for (start, at) in [("", 0), ("Before.\n\n", 9), ("Some words", 0)] {
            load(start)
            sable_select(Int32(at), Int32(at))
            var worst: Int32 = 0, heights: [Int32] = []
            for unit in "# A wide header".utf16 {
                sable_type(unit)
                worst = max(worst, drawn().off)
                heights.append(drawn().height)
            }
            // Moving away and back is what a click does.
            sable_select(0, 0)
            sable_select(Int32(at + 15), Int32(at + 15))
            check(worst <= 1, "the cursor stays with the text while \(start.debugDescription) gains a header (off by at most \(worst) px)")
            check(heights.last == drawn().height, "the cursor grows with the header (\(heights), \(drawn().height) after a click)")
        }
        load("")
        type("# Title")
        type("\n")
        note("cursor on the empty line after a header: \(drawn().height) px tall")
        type("a")
        note("cursor after a letter there: \(drawn().height) px tall")
    }

    private func emphasis() {
        load("one two three")
        sable_select(4, 7)
        app.editor.wrap("**")
        check(text == "one **two** three" && format(at: 7).bold == 1, "Ctrl+B makes the selection bold (\(text.debugDescription))")
        app.editor.wrap("**")
        check(text == "one two three" && format(at: 5).bold == 0, "Ctrl+B again takes it off (\(text.debugDescription))")
        app.editor.step(redo: false)
        check(text == "one **two** three", "undo takes back one shortcut at a time (\(text.debugDescription))")
        load("")
        app.editor.wrap("*")
        type("a")
        app.editor.wrap("*")
        type(" b")
        check(text == "*a* b" && format(at: 1).italic == 1 && format(at: 4).italic == 0, "Ctrl+I starts and ends italics while typing (\(text.debugDescription))")
    }

    private func zoom() {
        load("One line.")
        let normal = sable_column_width()
        sable_set_zoom(65)
        let small = sable_column_width()
        sable_set_zoom(10)
        check(sable_zoom() == 65, "zoom stops at 65%")
        sable_set_zoom(100)
        check(abs(Double(small) / Double(normal) - 0.65) < 0.02 && sable_column_width() == normal, "the column narrows with the text (\(normal) px, \(small) px at 65%)")
    }

    private func room() {
        let page = sable_page_height()
        func last() -> Int32 { sable_line_y(sable_text_length()) }
        load((1...80).map { "Line \($0)." }.joined(separator: "\n"))
        let bottom = sable_scroll_bottom()
        check(abs(last() - page / 2) < 40, "the last line scrolls up to the middle of the window (\(last()) of \(page) px)")

        // Each way of writing at the end leaves the page still until the line comes near the bottom.
        for start in [page / 2 - 6, page - 260] {
            load((1...80).map { "Line \($0)." }.joined(separator: "\n"))
            sable_scroll_to(bottom - (start - (page / 2 - 6)))
            let before = last()
            sable_click(sable_text_length())
            let clicked = last()
            sable_select(sable_text_length(), sable_text_length())
            let selected = last()
            type("a")
            type("b")
            check(abs(clicked - before) <= 1 && abs(last() - before) <= 1, "clicking and typing on the last line leave the page still (\(before), \(clicked), \(selected), \(last()) px)")
            var steps = [last()]
            for _ in 1...14 { type("\n"); steps.append(last()); type("c"); steps.append(last()) }
            check(zip(steps, steps.dropFirst()).allSatisfy { $1 >= $0 - 1 }, "new lines move down the page without jumping back (\(steps))")
            let gap = page - steps.last!
            check(gap >= 100 && gap < 180, "the line being written keeps room beneath it (\(gap) px)")
        }
        load("One line.")
        sable_select(9, 9)
        type(" More.")
        check(last() == sable_line_y(0) && sable_line_y(0) > 0, "a short page stays put (\(last()) px)")
    }

    private func files() {
        func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
        func write(_ name: String, _ bytes: [UInt8]) { try! Data(bytes).write(to: URL(fileURLWithPath: path(name))) }
        func read(_ name: String) -> [UInt8] { (try? Data(contentsOf: URL(fileURLWithPath: path(name)))).map(Array.init) ?? [] }

        for (name, content) in [("unix.md", "# Héllo 🌙\n\nTwo\n"), ("windows.md", "# Héllo\r\n\r\nTwo\r\n"), ("mark.md", "\u{FEFF}One\r\nTwo"),
                                ("empty.md", ""), ("rtf.md", "{\\rtf1 \\b not formatting}\n"), ("tabs.md", "\tOne\u{A0}two \n\n\n")] {
            write(name, Array(content.utf8))
            check(app.open(path: path(name)) == nil, "\(name) opens for editing")
            check(app.save(to: path(name), overwriting: false) == .saved && read(name) == Array(content.utf8), "\(name) saves back byte for byte")
        }
        _ = app.open(path: path("windows.md"))
        sable_select(0, 0)
        type("New\n")
        check(app.save(to: path("windows.md"), overwriting: false) == .saved && read("windows.md") == Array("New\r\n# Héllo\r\n\r\nTwo\r\n".utf8),
              "an edit keeps the file's own line endings")
        write("windows.md", Array("Someone else".utf8))
        check(app.save(to: path("windows.md"), overwriting: false) == .changedOnDisk && read("windows.md") == Array("Someone else".utf8),
              "a file changed elsewhere isn't overwritten without asking")

        write("mixed.md", Array("One\r\nTwo\nThree".utf8))
        check(app.open(path: path("mixed.md")) != nil, "mixed line endings open for reading only")
        write("nul.md", [65, 0, 66])
        check(app.open(path: path("nul.md")) != nil, "a file with a null byte opens for reading only")
        write("separator.md", Array("One\u{2028}Two".utf8))
        check(app.open(path: path("separator.md")) != nil, "a line separator the editor can't hold opens for reading only")
        write("latin.md", [72, 0xE9, 72])
        check(app.open(path: path("latin.md")) != nil && read("latin.md") == [72, 0xE9, 72], "text that isn't UTF-8 is refused, untouched")

        _ = app.open(path: path("unix.md"))
        check(app.save(to: path("new name é.md"), overwriting: false) == .saved && read("new name é.md") == read("unix.md"), "Save As writes a new file")
        if case .failed = app.save(to: path("missing/none.md"), overwriting: false) { check(true, "saving into a missing folder reports an error") }
        else { check(false, "saving into a missing folder reports an error") }
        let left = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        check(!left.contains { $0.hasSuffix(".new") || $0.hasSuffix(".old") }, "no temporary files are left behind")
        app.startEmpty()
    }

    private func commands() {
        func run(_ command: Commands.Command) { Commands.run(command.rawValue, in: app) }
        load("One\nTwo")
        sable_select(0, 0)
        run(.heading)
        check(text == "# One\nTwo" && format(at: 3).bold == 1, "the heading command makes a heading (\(text.debugDescription))")
        app.editor.step(redo: false)
        check(text == "One\nTwo", "one undo takes it back (\(text.debugDescription))")
        sable_select(0, 7)
        run(.bullets)
        check(text == "- One\n- Two", "the list command marks every selected line (\(text.debugDescription))")
        load("word")
        sable_select(0, 4)
        run(.link)
        check(text.hasPrefix("[word]("), "the link command wraps the selection (\(text.debugDescription))")
        load("One")
        run(.selectAll)
        type("x")
        check(text == "x", "Select All selects the page (\(text.debugDescription))")
        load("a < b & c")
        let width = sable_column_width()
        run(.fullScreen)
        check(sable_full_screen() == 1, "full screen fills the screen")
        run(.fullScreen)
        check(sable_full_screen() == 0 && sable_column_width() == width, "and gives the window back")
    }

    private func look() {
        load("Ink and [a link](x)")
        for spec in Commands.themes {
            app.change { $0.theme = spec.id }
            if format(at: 0).color != Editor.ink { check(false, "\(spec.name) colors the text") }
            let bar = sable_menu_bar_color()
            if bar != Backdrop.chrome(app.settings) { check(false, "\(spec.name) colors the menu bar (\(String(bar, radix: 16)))") }
        }
        check(true, "\(Commands.themes.count) themes apply")
        app.change { $0.theme = "paper"; $0.font = "Cambria"; $0.size = 18 }
        check(format(at: 0).size == 18 && format(at: 0).color == Editor.ink, "text size and theme apply to what's on the page")
        load("")
        type("a")
        check(format(at: 0).size == 18, "and to what's typed next")
        app.change { $0 = Settings() }
        check(format(at: 0).size == 14, "and go back")
    }

    private func focus() {
        load("First one.\n\nSecond\nstill second.\n\nThird.")
        app.editor.focusing = true
        let ink = Editor.ink
        sable_select(14, 14)
        check(format(at: 0).color != ink && format(at: 13).color == ink && format(at: 22).color == ink && format(at: 36).color != ink,
              "paragraph focus dims everything but the paragraph with the cursor")
        sable_select(sable_text_length(), sable_text_length())
        check(format(at: 13).color != ink && format(at: 36).color == ink, "and follows the cursor")
        type("\n\nNew")
        let end = Int(sable_text_length()) - 1
        check(format(at: end).color == ink && format(at: 36).color != ink, "a new paragraph is lit as it's typed (\(text.debugDescription))")
        app.editor.focusing = false
        check(format(at: 0).color == ink, "turning it off lights the page again")
    }

    private func fading() {
        load((1...40).map { "Paragraph \($0)." }.joined(separator: "\n\n"))
        app.editor.focusing = true
        defer { app.editor.focusing = false }
        func place(_ number: Int) -> Int { (text as NSString).range(of: "Paragraph \(number).").location }
        func ink(_ number: Int) -> Int { Int(format(at: place(number)).color >> 8 & 255) }
        sable_select(Int32(place(20)), Int32(place(20)))
        let below = (20...40).map(ink), above = (1...20).reversed().map(ink)
        check(zip(below, below.dropFirst()).allSatisfy { $0 >= $1 } && zip(above, above.dropFirst()).allSatisfy { $0 >= $1 } && Set(below).count > 5,
              "paragraphs fade the farther they are from the one being written (\(below))")
        sable_select(Int32(place(25)), Int32(place(25)))
        check((25...40).map(ink) == Array(below.prefix(16)), "and the fade follows the cursor")
        type("Some more words. ")
        check((26...40).map(ink) == Array(below.prefix(16).dropFirst()), "typing leaves it as it was")
    }

    private func backdrop() {
        func channel(_ color: UInt32) -> Int { Int(color & 255) + Int(color >> 8 & 255) + Int(color >> 16 & 255) }
        load("")
        check(sable_page_is_clear() == 1, "the page lets what's behind it show")
        app.change { $0.theme = "graphite" }
        let middle = channel(sable_screen_color(50, 50)), side = channel(sable_screen_color(1, 50)), top = channel(sable_screen_color(30, 1))
        check(abs(middle - channel(Editor.paper)) <= 3 && side < middle - 15 && top < middle - 15, "a dark page darkens toward its edges (\(middle) in the middle, \(side) at the side, \(top) at the top)")
        app.change { $0.edges = false }
        check(abs(channel(sable_screen_color(1, 50)) - middle) <= 3, "unless that's turned off")
        app.change { $0 = Settings(); $0.theme = "parchment" }
        check(sable_screen_color(1, 50) == Editor.paper, "a light page stays even")
        load("One two three")
        sable_select(0, 0)
        app.change { $0 = Settings() }
        // Under the text and past its end, where there is only paper.
        let through = sable_click(13)
        var start: Int32 = 0, end: Int32 = 0
        sable_get_selection(&start, &end)
        check(start == 13, "a click on the empty page reaches the text (\(["directly", "through the backdrop", "but something covers the window"][Int(through)]))")
        for theme in ["arcane", "starfall", "cosmic", "graphite"] {
            app.change { $0.theme = theme }
            let busy = sable_busy_milliseconds()
            sable_wait(3000)
            note("\(theme): lights \(sable_lights_drift() == 1 ? "moving" : "still"), \(sable_busy_milliseconds() - busy) ms of processor time in 3 seconds with nothing typed")
        }
        app.change { $0.theme = "starfall"; $0.lights = false }
        check(sable_lights_drift() == 0, "the lights can be turned off")
        app.change { $0 = Settings() }
    }

    private func find() {
        load("The harbor. the Harbor, THE HARBOR. É é")
        sable_select(0, 0)
        sable_show_find(1)
        withUTF16("harbor") { text, _ in sable_set_find_text(text) }
        func selected() -> Int32 { var start: Int32 = 0, end: Int32 = 0; sable_get_selection(&start, &end); return end - start == 6 ? start : -1 }
        var found = [selected()]
        for _ in 1...3 { app.find(SABLE_FIND_NEXT); found.append(selected()) }
        app.find(SABLE_FIND_PREVIOUS)
        found.append(selected())
        check(found == [4, 16, 28, 4, 28], "Find goes through every match, whatever its capitals, and around (\(found))")
        check(app.editor.matches(of: "é").count == 2, "accented letters match either way too")
        check(app.editor.matches(of: "ship").isEmpty && app.editor.matches(of: "").isEmpty, "no match is no match")
        check(text == "The harbor. the Harbor, THE HARBOR. É é", "finding changes nothing")
        app.find(SABLE_FIND_CLOSE)
        check(sable_find_shown() == 0, "the find bar closes")
    }

    private func reading() {
        let source = "---\nmood: grim\n---\n# One *two*\n\nSee **bold** and [a link](https://example.com), [bad](file:///c:/x).\n\n<!-- a note -->\n- item\n\n***\n\n> said\n"
        load(source)
        app.toggleReading()
        let shown = String(decoding: app.reader.units, as: UTF16.self)
        check(shown == "One two\rSee bold and a link, bad.\r•  item\r*  *  *\rsaid", "reading mode shows the words without the marks (\(shown.debugDescription))")
        func place(_ words: String) -> Int { (shown as NSString).range(of: words).location }
        check(app.link(at: place("a link"), open: false) && !app.link(at: place("bad"), open: false) && !app.link(at: 0, open: false), "web links work there, and links to files don't")
        withUTF16("BOLD") { text, _ in sable_set_find_text(text) }
        app.find(SABLE_FIND_NEXT)
        var start: Int32 = 0, end: Int32 = 0
        sable_page_selection(&start, &end)
        check(Int(start) == place("bold") && end - start == 4, "Find works on the reading page")
        Commands.run(Commands.Command.bold.rawValue, in: app)
        app.change { $0.size = 20 }
        app.change { $0.size = 14 }
        app.escape()
        check(!app.reading && text == source && sable_can_undo() == 0, "and leaving it finds the document untouched")

        load((1...300).map { "Paragraph \($0) with *some* words in it." }.joined(separator: "\n\n"))
        let line = { (position: Int32) -> String in
            let rest = (self.text as NSString).substring(from: Int(position))
            return String(rest.drop { $0 == "\n" }.prefix { $0 != "." })
        }
        sable_scroll_to_position(Int32((text as NSString).range(of: "Paragraph 150 ").location))
        let before = sable_top_position()
        app.toggleReading()
        let page = String(decoding: app.reader.units.dropFirst(Int(sable_top_position())), as: UTF16.self)
        check(page.hasPrefix("Paragraph 150 ") || page.hasPrefix("Paragraph 149 "), "reading opens at the same paragraph (\(page.prefix(14)))")
        app.toggleReading()
        check(sable_top_position() == before, "going straight back leaves the editor where it was")
        app.toggleReading()
        sable_scroll_to_position(Int32((String(decoding: app.reader.units, as: UTF16.self) as NSString).range(of: "Paragraph 40 ").location))
        app.toggleReading()
        check(line(sable_top_position()).hasPrefix("Paragraph 40 "), "reading on takes the editor along (\(line(sable_top_position()).prefix(14)))")
    }

    private func toolbar() {
        load("word")
        sable_wait(1500)
        check(sable_bar_shown() == 0 && sable_bar_glide() == 0, "the toolbar waits out of sight (\(sable_bar_glide())%)")
        sable_focus_bar()
        sable_wait(150)
        let halfway = sable_bar_glide()
        sable_wait(500)
        check(halfway > 5 && halfway < 95 && sable_bar_glide() == 100, "it glides in instead of popping up (\(halfway)% after 150 ms)")
        app.change { $0.tools = Tool.writers; $0.toolbarHides = false }
        check(sable_bar_shown() == 1 && sable_bar_count() == Int32(Tool.writers.count + 1), "a toolbar that stays put shows its tools (\(sable_bar_count()))")
        sable_select(0, 4)
        sable_press_button(Commands.Command.bold.rawValue)
        check(text == "**word**", "its buttons act on the selection (\(text.debugDescription))")
        sable_press_button(Commands.Command.reading.rawValue)
        sable_press_button(Commands.Command.bold.rawValue)
        check(app.reading && text == "**word**", "and the ones that change text rest while reading")
        sable_press_button(Commands.Command.reading.rawValue)
        app.toggleFullScreen()
        check(sable_bar_count() == Int32(Tool.writers.count + 3), "full screen adds the menus and the way out")
        app.change { $0.toolbar = false }
        check(sable_bar_count() == 2, "even with the toolbar turned off")
        app.escape()
        check(sable_full_screen() == 0 && sable_bar_shown() == 0, "Escape leaves full screen")
        app.change { $0 = Settings() }
    }

    private func settingsWindow() {
        for tab in SettingsWindow.Tab.allCases {
            app.settingsWindow.show(tab, app.settings)
            check(sable_settings_count() > 3, "everything in \(tab.title) settings fits (\(sable_settings_count()) buttons)")
        }
        app.settingsWindow.show(.typeface, app.settings)
        load("Text")
        sable_press_button(Commands.Command.larger.rawValue)
        sable_press_button(Commands.Command.wider.rawValue)
        check(app.settings.size == 15 && format(at: 0).size == 15 && app.settings.width == 720, "its buttons change the page at once")
        sable_press_button(Commands.fontBase + 1)
        check(app.settings.font == Settings.fonts[1] && sable_settings_count() > 3, "and choosing a font keeps it open")
        sable_press_button(Commands.Command.resetStyle.rawValue)
        check(app.settings == Settings(), "Reset puts the usual look back")
        load("# A")
        app.change { $0.dimMarkers = false }
        check(format(at: 0).color == Editor.ink, "Markdown symbols can keep their full color")
        app.change { $0 = Settings() }
        check(format(at: 0).color != Editor.ink, "or be dimmed")
        sable_settings_close()
        check(sable_settings_shown() == 0, "it closes")
    }

    private func scrolling() {
        app.change { $0.scrolling = .center }
        load((1...60).map { "Line \($0)" }.joined(separator: "\n\n"))
        sable_select(sable_text_length(), sable_text_length())
        var places: [Int32] = []
        for _ in 1...4 { type("\n\nMore"); places.append(sable_line_y(sable_text_length())) }
        let middle = sable_page_height() / 2
        check(places.allSatisfy { abs($0 - middle) < 60 }, "centered scrolling keeps the line being written in the middle (\(places) of \(middle * 2) px)")
        app.change { $0 = Settings() }
    }

    private func remembering() {
        Settings.path = folder.appendingPathComponent("made for it/settings.json").path
        defer { Settings.path = nil }
        check(Settings.load() == Settings(), "with nothing remembered, the usual look")
        var settings = Settings()
        settings.theme = "parchment"
        settings.size = 16
        settings.width = 600
        settings.scrolling = .center
        settings.tools = Tool.writers
        settings.toolbarHides = false
        settings.window = [10, 20, 900, 700, 0]
        for index in 1...10 { settings.remember("C:\\Story \(index).md") }
        settings.remember("c:\\story 5.md")
        settings.save()
        check(Settings.load() == settings && settings.recent.count == 8 && settings.recent[0] == "c:\\story 5.md", "settings and recent files come back (\(settings.recent.count) files)")
        try? Data("{\"size\": \"big\", \"theme\": \"mist\", \"window\": [1]}".utf8).write(to: URL(fileURLWithPath: Settings.path!))
        let partly = Settings.load()
        check(partly.theme == "mist" && partly.size == 14 && partly.window == nil, "a damaged setting falls back by itself")
        try? Data("not json".utf8).write(to: URL(fileURLWithPath: Settings.path!))
        check(Settings.load() == Settings(), "a damaged file falls back to the usual look")

        let story = folder.appendingPathComponent("story.md")
        try? Data("Before".utf8).write(to: story)
        _ = app.open(path: story.path)
        try? Data("After".utf8).write(to: story)
        app.cameToFront()
        check(text == "After", "a file changed elsewhere shows its new version")
        type("Mine ")
        try? Data("Again".utf8).write(to: story)
        app.cameToFront()
        check(text == "Mine After", "but never over unsaved writing (\(text.debugDescription))")
        app.startEmpty()
    }

    // MARK: Speed

    private func milliseconds(_ body: () -> Void) -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        body()
        return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    }

    private func speed() {
        let paragraph = "The harbor went dark at *a quarter past nine*, and **nobody** in Saltmarsh Row said a word about it. Marren counted the lamps twice, "
            + "then a third time for luck, and wrote the number down before the wind could argue. There had been eleven last night."
        for words in [2_000, 20_000, 100_000] {
            var parts: [String] = []
            for index in 0..<(words / 42) { parts.append(index % 25 == 0 ? "## Chapter \(index / 25 + 1)" : paragraph) }
            let manuscript = parts.joined(separator: "\n\n")
            let opening = milliseconds { load(manuscript) }
            let middle = (manuscript as NSString).range(of: "Marren", options: [], range: NSRange(location: manuscript.utf16.count / 2, length: manuscript.utf16.count / 2)).location
            sable_select(Int32(middle), Int32(middle))
            var times: [Double] = []
            for unit in String(repeating: "Quick *brown* foxes. ", count: 10).utf16 { times.append(milliseconds { sable_type(unit) }) }
            times.sort()
            func at(_ part: Double) -> String { String(format: "%.1f", times[min(times.count - 1, Int(Double(times.count) * part))]) }
            app.editor.focusing = true
            let focused = String("More *brown* foxes. ").utf16.map { unit in milliseconds { sable_type(unit) } }.sorted()
            app.editor.focusing = false
            note("speed \(words) words with paragraph focus: each keystroke \(String(format: "%.1f", focused[focused.count / 2])) ms typical, \(String(format: "%.1f", focused.last!)) ms worst")
            note("speed \(words) words: opens in \(Int(opening)) ms; each keystroke \(at(0.5)) ms typical, \(at(0.95)) ms at the 95th percentile, \(at(1)) ms worst")
        }
    }
}
