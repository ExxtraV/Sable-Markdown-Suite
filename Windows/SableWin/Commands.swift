import CSableWin
import Foundation
import QuillCore

/// The menus, their shortcuts, and what each item does. The shortcuts follow the Mac app's, with Ctrl for Command.
enum Commands {
    enum Command: Int32 {
        case new = 1, open, save, saveAs, exit
        case undo, redo, cut, copy, paste, selectAll, find, findNext, findPrevious
        case bold, italic, strikethrough, code, link, heading, quote, bullets, numbers, tasks, sceneBreak
        case focus, fullScreen, zoomIn, zoomOut, actualSize
    }
    private static let recentBase: Int32 = 1000, themeBase: Int32 = 1100, fontBase: Int32 = 1200, sizeBase: Int32 = 1300
    nonisolated(unsafe) private static var recentMenu: Int32 = 0

    /// The themes that are only paper and ink. The others drift with light, which this version can't draw yet.
    static let themes = ThemePalette.all.filter { !$0.particles && $0.haze == nil }

    private static func menu(_ title: String, in parent: Int32 = 0) -> Int32 { withUTF16(title) { text, _ in sable_add_menu(text, parent) } }

    static func build() {
        func add(_ menu: Int32, _ command: Command, _ title: String, _ shortcut: String = "", key: Int32 = 0, _ modifiers: Int = 0) {
            withUTF16(shortcut.isEmpty ? title : "\(title)\t\(shortcut)") { text, _ in sable_add_item(menu, command.rawValue, text, key, Int32(modifiers)) }
        }
        func line(_ menu: Int32) { withUTF16("") { text, _ in sable_add_item(menu, 0, text, 0, 0) } }
        func letter(_ character: Character) -> Int32 { Int32(character.asciiValue!) }
        let control = Int(SABLE_CONTROL), shift = Int(SABLE_SHIFT)

        let file = menu("&File")
        add(file, .new, "&New", "Ctrl+N", key: letter("N"), control)
        add(file, .open, "&Open…", "Ctrl+O", key: letter("O"), control)
        recentMenu = menu("Open &Recent", in: file)
        line(file)
        add(file, .save, "&Save", "Ctrl+S", key: letter("S"), control)
        add(file, .saveAs, "Save &As…", "Ctrl+Shift+S", key: letter("S"), control | shift)
        line(file)
        add(file, .exit, "E&xit")

        // Shortcuts without a key here are the text control's own, and only shown.
        let edit = menu("&Edit")
        add(edit, .undo, "&Undo", "Ctrl+Z")
        add(edit, .redo, "&Redo", "Ctrl+Y")
        line(edit)
        add(edit, .cut, "Cu&t", "Ctrl+X")
        add(edit, .copy, "&Copy", "Ctrl+C")
        add(edit, .paste, "&Paste", "Ctrl+V")
        add(edit, .selectAll, "Select &All", "Ctrl+A")
        line(edit)
        add(edit, .find, "&Find…", "Ctrl+F", key: letter("F"), control)
        add(edit, .findNext, "Find &Next", "F3", key: 0x72)
        add(edit, .findPrevious, "Find Pre&vious", "Shift+F3", key: 0x72, shift)

        let format = menu("F&ormat")
        add(format, .bold, "&Bold", "Ctrl+B", key: letter("B"), control)
        add(format, .italic, "&Italic", "Ctrl+I", key: letter("I"), control)
        add(format, .strikethrough, "&Strikethrough", "Ctrl+Shift+X", key: letter("X"), control | shift)
        add(format, .code, "&Code")
        add(format, .link, "&Link", "Ctrl+K", key: letter("K"), control)
        line(format)
        add(format, .heading, "&Heading", "Ctrl+Shift+H", key: letter("H"), control | shift)
        add(format, .quote, "&Quote")
        add(format, .bullets, "B&ulleted List", "Ctrl+Shift+8", key: letter("8"), control | shift)
        add(format, .numbers, "&Numbered List", "Ctrl+Shift+7", key: letter("7"), control | shift)
        add(format, .tasks, "&Task List")
        add(format, .sceneBreak, "Scene B&reak", "Ctrl+Shift+L", key: letter("L"), control | shift)

        let view = menu("&View")
        add(view, .focus, "&Paragraph Focus", "Ctrl+Shift+F", key: letter("F"), control | shift)
        add(view, .fullScreen, "&Full Screen", "F11", key: 0x7A)
        line(view)
        let theme = menu("&Theme", in: view), font = menu("F&ont", in: view), size = menu("Text &Size", in: view)
        for (index, spec) in themes.enumerated() { item(theme, themeBase + Int32(index), spec.name) }
        for (index, name) in Settings.fonts.enumerated() { item(font, fontBase + Int32(index), name) }
        for (index, points) in Settings.sizes.enumerated() { item(size, sizeBase + Int32(index), "\(points)") }
        line(view)
        add(view, .zoomIn, "Zoom &In", "Ctrl+Plus")
        add(view, .zoomOut, "Zoom &Out", "Ctrl+Minus")
        add(view, .actualSize, "&Actual Size", "Ctrl+0")
    }

    private static func item(_ menu: Int32, _ command: Int32, _ title: String) {
        withUTF16(title.replacingOccurrences(of: "&", with: "&&")) { text, _ in sable_add_item(menu, command, text, 0, 0) }
    }

    static func showRecent(_ paths: [String]) {
        guard recentMenu != 0 else { return }
        sable_clear_menu(recentMenu)
        for (index, path) in paths.enumerated() { item(recentMenu, recentBase + Int32(index), path) }
        if paths.isEmpty {
            item(recentMenu, recentBase, "No Recent Files")
            sable_enable_item(recentBase, 0)
        }
    }

    /// Ticks what's in use.
    static func check(_ settings: Settings) {
        sable_check_item(Command.focus.rawValue, settings.focus ? 1 : 0)
        for (index, spec) in themes.enumerated() { sable_check_item(themeBase + Int32(index), spec.id == settings.theme ? 1 : 0) }
        for (index, name) in Settings.fonts.enumerated() { sable_check_item(fontBase + Int32(index), name == settings.font ? 1 : 0) }
        for (index, points) in Settings.sizes.enumerated() { sable_check_item(sizeBase + Int32(index), points == settings.size ? 1 : 0) }
    }

    static func run(_ id: Int32, in app: App) {
        switch id {
        case sizeBase..<(sizeBase + Int32(Settings.sizes.count)): app.change { $0.size = Settings.sizes[Int(id - sizeBase)] }
        case fontBase..<(fontBase + Int32(Settings.fonts.count)): app.change { $0.font = Settings.fonts[Int(id - fontBase)] }
        case themeBase..<(themeBase + Int32(themes.count)): app.change { $0.theme = themes[Int(id - themeBase)].id }
        case recentBase..<(recentBase + Int32(Settings.mostRecent)): app.openRecent(Int(id - recentBase))
        default: if let command = Command(rawValue: id) { run(command, in: app) }
        }
    }

    private static func run(_ command: Command, in app: App) {
        func ordinary(_ action: Int32) { sable_edit(action) }
        func write(_ body: () -> Void) { if app.canWrite { body() } }
        func apply(_ edit: @escaping (String, NSRange) -> TextEdit?) { write { app.editor.apply(edit) } }
        switch command {
        case .new: app.new()
        case .open: app.chooseAndOpen()
        case .save: app.save(as: false)
        case .saveAs: app.save(as: true)
        case .exit: sable_quit()
        case .undo: ordinary(SABLE_UNDO)
        case .redo: ordinary(SABLE_REDO)
        case .cut: ordinary(SABLE_CUT)
        case .copy: ordinary(SABLE_COPY)
        case .paste: ordinary(SABLE_PASTE)
        case .selectAll: ordinary(SABLE_SELECT_ALL)
        case .find: sable_show_find(1)
        case .findNext: app.find(SABLE_FIND_NEXT)
        case .findPrevious: app.find(SABLE_FIND_PREVIOUS)
        case .bold: write { app.editor.wrap("**") }
        case .italic: write { app.editor.wrap("*") }
        case .strikethrough: write { app.editor.wrap("~~") }
        case .code: write { app.editor.wrap("`") }
        case .link: apply { MarkdownEditing.link(in: $0, selection: $1, clipboard: nil) }
        case .heading: apply { MarkdownEditing.cycleHeading(in: $0, selection: $1) }
        case .quote: apply { MarkdownEditing.toggleLine(.quote, in: $0, selection: $1) }
        case .bullets: apply { MarkdownEditing.toggleLine(.bullet, in: $0, selection: $1) }
        case .numbers: apply { MarkdownEditing.toggleLine(.numbered, in: $0, selection: $1) }
        case .tasks: apply { MarkdownEditing.toggleLine(.task, in: $0, selection: $1) }
        case .sceneBreak: apply { MarkdownEditing.horizontalRule(in: $0, selection: $1) }
        case .focus: app.change { $0.focus.toggle() }
        case .fullScreen: sable_set_full_screen(sable_full_screen() == 0 ? 1 : 0)
        case .zoomIn: sable_set_zoom(sable_zoom() + 5)
        case .zoomOut: sable_set_zoom(sable_zoom() - 5)
        case .actualSize: sable_set_zoom(100)
        }
    }
}
