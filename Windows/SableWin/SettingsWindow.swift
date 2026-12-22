import CSableWin
import Foundation
import QuillCore

/// The settings window: the Mac app's writing settings that this version can honor. Each change shows on the page at once.
final class SettingsWindow {
    enum Tab: Int32, CaseIterable {
        case theme, typeface, writing, toolbar
        var title: String { ["Theme", "Typeface", "Writing", "Toolbar"][Int(rawValue)] }
    }
    private var tab = Tab.theme
    private enum Value: Int32 { case size = 3000, width, spacing, edges }

    /// Fills the window, keeping the keyboard on the button that was just pressed.
    func show(_ tab: Tab, _ settings: Settings, focusing command: Int32? = nil) {
        self.tab = tab
        withUTF16("Settings") { title, _ in sable_settings_begin(title) }
        row("Show")
        for tab in Tab.allCases { add(Commands.tabBase + tab.rawValue, tab.title) }
        switch tab {
        case .theme: theme(settings)
        case .typeface: typeface(settings)
        case .writing: writing()
        case .toolbar: toolbar()
        }
        Commands.check(settings)
        for other in Tab.allCases { sable_check_item(Commands.tabBase + other.rawValue, other == tab ? 1 : 0) }
        sable_settings_show(command ?? Commands.tabBase + tab.rawValue)
    }

    /// After a change made here or anywhere else. Only a different font changes which buttons there are.
    func update(_ settings: Settings, from old: Settings) {
        guard sable_settings_shown() != 0 else { return }
        if tab == .typeface, settings.font != old.font {
            show(tab, settings, focusing: Settings.fonts.firstIndex(of: settings.font).map { Commands.fontBase + Int32($0) } ?? Commands.Command.otherFont.rawValue)
        }
        set(.size, "\(settings.size) pt")
        set(.width, "\(settings.width)")
        set(.spacing, Self.spacing(settings))
        set(.edges, "\(settings.edgeStrength)%")
    }

    private func theme(_ settings: Settings) {
        heading("Theme")
        for (index, theme) in Commands.themes.enumerated() {
            withUTF16(theme.name) { name, _ in sable_settings_swatch(Commands.themeBase + Int32(index), name, Editor.color(theme.paperColor), Editor.color(theme.inkColor)) }
        }
        heading("Behind the words")
        add(Commands.Command.edges.rawValue, "Darken toward the edges (dark themes)", SABLE_SWITCH)
        stepper("Edge darkness", .edges, "\(settings.edgeStrength)%", less: .lighterEdges, more: .darkerEdges)
        add(Commands.Command.lights.rawValue, "Drifting lights (Arcane, Starfall, and Cosmic)", SABLE_SWITCH)
        note("The page is lightest around your text, so the eye settles there. The lights rest while you\u{2019}re in another app, and stay off when Windows is set to show no animations.")
    }

    private func typeface(_ settings: Settings) {
        heading("Typeface")
        row("Writing font")
        for (index, name) in Settings.fonts.enumerated() { add(Commands.fontBase + Int32(index), name) }
        add(Commands.Command.otherFont.rawValue, Settings.fonts.contains(settings.font) ? "Other Font…" : "\(settings.font)…")
        stepper("Size", .size, "\(settings.size) pt", less: .smaller, more: .larger)
        stepper("Page width", .width, "\(settings.width)", less: .narrower, more: .wider)
        stepper("Line spacing", .spacing, Self.spacing(settings), less: .tighter, more: .looser)
        row("")
        add(Commands.Command.resetStyle.rawValue, "Reset Writing Style")
    }

    private func writing() {
        heading("Scrolling")
        row("As I write")
        for (index, kind) in Settings.Scrolling.allCases.enumerated() { add(Commands.scrollBase + Int32(index), kind.title) }
        note("Room Past the End lets you scroll the last line up to the middle. Centered keeps the line you\u{2019}re writing there.")
        heading("Page")
        add(Commands.Command.focus.rawValue, "Fade everything except the paragraph I\u{2019}m writing", SABLE_SWITCH)
        row("The rest")
        add(Commands.Command.fadeGradually.rawValue, "Fades Gradually")
        add(Commands.Command.dimEvenly.rawValue, "Dims Evenly")
        add(Commands.Command.dimMarkers.rawValue, "Dim Markdown symbols (stars, hashes, brackets)", SABLE_SWITCH)
    }

    private func toolbar() {
        heading("Toolbar")
        add(Commands.Command.toolbar.rawValue, "Show toolbar", SABLE_SWITCH)
        add(Commands.Command.toolbarHides.rawValue, "Hide when not in use", SABLE_SWITCH)
        note("While it hides, move the pointer near the top edge to bring it back, or press F6. In full screen the menus are there too.")
        heading("Tools")
        row("Start from")
        add(Commands.Command.minimalTools.rawValue, "Minimal")
        add(Commands.Command.writersTools.rawValue, "Writer\u{2019}s Set")
        add(Commands.Command.everyTool.rawValue, "Everything")
        row("On the toolbar")
        for (index, tool) in Tool.all.enumerated() { add(Commands.toolBase + Int32(index), tool.title) }
    }

    // MARK: Pieces

    private static func spacing(_ settings: Settings) -> String { String(format: "%.2f", Double(settings.spacing) / 100) }
    private func heading(_ text: String) { withUTF16(text) { text, _ in sable_settings_heading(text) } }
    private func note(_ text: String) { withUTF16(text) { text, _ in sable_settings_note(text) } }
    private func row(_ text: String) { withUTF16(text) { text, _ in sable_settings_row(text) } }
    private func add(_ command: Int32, _ title: String, _ kind: Int32 = SABLE_BUTTON, glyph: String = "") {
        withUTF16(title) { title, _ in withUTF16(glyph) { glyph, _ in sable_settings_add(command, kind, title, glyph) } }
    }
    private func set(_ value: Value, _ text: String) { withUTF16(text) { text, _ in sable_settings_set_value(value.rawValue, text) } }
    private func stepper(_ name: String, _ value: Value, _ text: String, less: Commands.Command, more: Commands.Command) {
        row(name)
        add(less.rawValue, "\(name), less", glyph: "\u{2212}")
        withUTF16(text) { text, _ in sable_settings_value(value.rawValue, text) }
        add(more.rawValue, "\(name), more", glyph: "+")
    }
}
