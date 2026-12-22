import CSableWin
import Foundation

/// One button that can sit on the toolbar. The ids, names, and starting set are the Mac app's (`ToolbarLayout`).
struct Tool {
    let id: String, command: Commands.Command, kind: Int32, glyph: String, title: String, detail: String, shortcut: String, group: Int
    /// Stays on or off, and says which.
    var toggles = false

    static let all: [Tool] = [
        Tool(id: "reading", command: .reading, kind: SABLE_ICON, glyph: "\u{E736}", title: "Reading Mode", detail: "Read your work with the Markdown marks hidden.", shortcut: "Ctrl+Shift+R", group: 0, toggles: true),
        Tool(id: "style", command: .style, kind: SABLE_LETTER, glyph: "Aa", title: "Writing Style", detail: "Change the font, size, theme, and page width.", shortcut: "Ctrl+Comma", group: 0),
        Tool(id: "focus", command: .focus, kind: SABLE_FOCUS_LINES, glyph: "", title: "Paragraph Focus", detail: "Fade everything except the paragraph you\u{2019}re writing.", shortcut: "Ctrl+Shift+F", group: 0, toggles: true),
        Tool(id: "bold", command: .bold, kind: SABLE_LETTER_BOLD, glyph: "B", title: "Bold", detail: "Make the selected words bold.", shortcut: "Ctrl+B", group: 1),
        Tool(id: "italic", command: .italic, kind: SABLE_LETTER_ITALIC, glyph: "I", title: "Italic", detail: "Italicize the selected words.", shortcut: "Ctrl+I", group: 1),
        Tool(id: "strike", command: .strikethrough, kind: SABLE_LETTER_STRUCK, glyph: "S", title: "Strikethrough", detail: "Strike through the selected words.", shortcut: "Ctrl+Shift+X", group: 1),
        Tool(id: "code", command: .code, kind: SABLE_ICON, glyph: "\u{E943}", title: "Code", detail: "Set the selection as code.", shortcut: "", group: 1),
        Tool(id: "link", command: .link, kind: SABLE_ICON, glyph: "\u{E71B}", title: "Link", detail: "Turn the selection into a link.", shortcut: "Ctrl+K", group: 1),
        Tool(id: "heading", command: .heading, kind: SABLE_LETTER, glyph: "H", title: "Heading", detail: "Cycle the line through #, ##, ###, and plain.", shortcut: "Ctrl+Shift+H", group: 1),
        Tool(id: "quote", command: .quote, kind: SABLE_LETTER_BOLD, glyph: "\u{201D}", title: "Quote", detail: "Make the lines a block quote.", shortcut: "", group: 2),
        Tool(id: "bullets", command: .bullets, kind: SABLE_ICON, glyph: "\u{E8FD}", title: "Bulleted List", detail: "Make the lines a bulleted list.", shortcut: "Ctrl+Shift+8", group: 2),
        Tool(id: "numbers", command: .numbers, kind: SABLE_LETTER, glyph: "1.", title: "Numbered List", detail: "Make the lines a numbered list.", shortcut: "Ctrl+Shift+7", group: 2),
        Tool(id: "tasks", command: .tasks, kind: SABLE_ICON, glyph: "\u{E9D5}", title: "Task List", detail: "Make the lines a checklist.", shortcut: "", group: 2),
        Tool(id: "scenebreak", command: .sceneBreak, kind: SABLE_LETTER, glyph: "***", title: "Scene Break", detail: "Add a scene break (* * *) on its own line.", shortcut: "Ctrl+Shift+L", group: 2),
        Tool(id: "find", command: .find, kind: SABLE_ICON, glyph: "\u{E721}", title: "Find", detail: "Look for words in this file.", shortcut: "Ctrl+F", group: 3),
    ]
    private static let menus = Tool(id: "", command: .menus, kind: SABLE_ICON, glyph: "\u{E700}", title: "Menus", detail: "File, Edit, Format, and View.", shortcut: "Alt", group: -1)
    private static let options = Tool(id: "", command: .toolbarOptions, kind: SABLE_ICON, glyph: "\u{E712}", title: "Toolbar Options", detail: "Choose what\u{2019}s on this toolbar, or turn it off.", shortcut: "", group: 8)
    private static let window = Tool(id: "", command: .fullScreen, kind: SABLE_ICON, glyph: "\u{E73F}", title: "Leave Full Screen", detail: "Go back to a window.", shortcut: "F11", group: 9)

    static let minimal = ["reading", "style", "focus"]
    static let writers = ["reading", "style", "focus", "bold", "italic", "link", "heading", "quote", "bullets", "scenebreak"]

    nonisolated(unsafe) private static var shown: [String]?

    /// Puts the chosen tools on the toolbar. In full screen the menus join them, whatever was chosen.
    static func show(_ settings: Settings) {
        let full = sable_full_screen() != 0
        let chosen = settings.toolbar ? all.filter { settings.tools.contains($0.id) } + [options] : []
        let wanted = full ? [menus] + chosen + [window] : chosen
        defer {
            sable_bar_set(settings.toolbar ? 1 : 0, settings.toolbarHides ? 1 : 0)
            sable_lay_out(Int32(settings.width), settings.scrolling.code)
        }
        guard shown != wanted.map(\.title) else { return }
        shown = wanted.map(\.title)
        sable_bar_clear()
        var group = -1
        for tool in wanted {
            let name = tool.shortcut.isEmpty ? tool.title : "\(tool.title) (\(tool.shortcut))"
            withUTF16(tool.glyph) { glyph, _ in
                withUTF16(tool.title) { title, _ in
                    withUTF16("\(name)\r\n\(tool.detail)") { tip, _ in
                        sable_bar_add(tool.command.rawValue, tool.kind, glyph, title, tip, tool.toggles ? 1 : 0, tool.group != group ? 1 : 0)
                    }
                }
            }
            group = tool.group
        }
    }
}
