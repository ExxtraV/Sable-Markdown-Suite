# Where to customize

_This page is written by Claude Code._

A map of Sable's source for anyone changing it. [CONTRIBUTING.md](../CONTRIBUTING.md) covers building, checks, and pull requests.

- `Sources/QuillCore/Prose.swift`: prose matching and default word list.
- `Sources/QuillCore/FocusParagraph.swift`: Markdown paragraph boundaries for focus mode.
- `Sources/Quill/ZoomSteps.swift`: zoom limits and how the mouse wheel steps through them.
- `Sources/Quill/DeskQuieting.swift`, `Sources/Quill/QuietDesk.swift`: when the writing desk fades during steady typing and what brings it back. `scripts/check-desk-quieting.swift` checks it.
- `Sources/Quill/LookUp.swift`, `Sources/Quill/LookUpView.swift`: the look-up box (⌃⌘L) that finds a card or note by a few letters of its name. `scripts/check-look-up.swift` checks what it lists and how it ranks.
- `Sources/Quill/Workspaces.swift`, `Sources/Quill/WorldDesk.swift`, `Sources/Quill/WorldPage.swift`: a Fiction Project's World workspace (⌃⌘2): what it lists, its side of the desk with the Draft and World switch, and its page. The draft's editor stays in place behind it, and a World page is a `ParallelDocument` with its own undo. `scripts/check-workspaces.swift` checks what is listed and the line that leads back to the draft.
- `Sources/Quill/Presence.swift`: whether Sable is the app in use; the drifting backgrounds, the name shimmer, and the background file checks rest when it isn't. `scripts/check-presence.swift` checks it.
- `Sources/Quill/AmbientLayers.swift`: the drifting motes and Cosmic's nebula haze, drawn as layers that Core Animation moves, so the app does no work per frame. `scripts/check-ambient.swift` checks that the animations follow the motes' and clouds' paths.
- `Sources/Quill/FolderBrowser.swift`: folder access, file filtering, navigation, file menu, and the session-only view of a file's folder.
- `Sources/Quill/MarkdownFileTypes.swift`: which file extensions count as Markdown or text, shared by the desk, search, import, and the Open panel.
- `Sources/Quill/RecentFiles.swift`: the optional Recent tab's list (newest first, capped, only recorded while the tab is on).
- `Sources/Quill/FileHandlingSettings.swift`, `Sources/Quill/DefaultAppStatus.swift`: Settings → General sections for the default Markdown app and the optional writing folder.
- `Sources/Quill/BugReport.swift`, `Sources/Quill/BugReportView.swift`: Help → Report a Bug…, which builds a GitHub bug report link from what the writer types (and, only if they leave the checkbox on, their Sable and macOS versions and Mac model), and finds a recent Sable crash report to show only when asked. Nothing is sent; the writer submits the report in their browser. `scripts/check-bug-report.swift` checks it.
- `Sources/Quill/SampleProject.swift`, `Examples/Sable Sample Project`: the sample Fiction Project (*Northwatch*) that ships in the app; it is copied into Documents on first launch or from Help → Open Sample Project, never edited in the app. `scripts/check-sample-project.swift` checks it.
- `Sources/Quill/ReferencePane.swift`: general parallel Markdown reading and editing pane.
- `Sources/Quill/ReferenceDocument.swift`: tracked parallel document saving, and stopping when the file changed outside Sable.
- `Sources/Quill/SafeFile.swift`: coordinated, all-or-nothing reads and writes for Find & Replace, revisions, and copies kept in the Trash.
- `Sources/Quill/ReadingView.swift`: native formatted reading view.
- `Sources/QuillCore/ReadingMap.swift`: matches places in the file with places on the reading page, so switching between writing and reading keeps your place. `scripts/check-reading-position.swift` covers it.
- `Sources/Quill/Export.swift`, `Sources/Quill/ExportLayout.swift`, `Sources/Quill/ExportViews.swift`: PDF, EPUB, Word, and Markdown export; the layout choices and the Manuscript and Book looks they start from; the Export sheet.
- `Sources/QuillCore/SentenceStructure.swift`: local parts-of-speech tagging.
- `Sources/Quill/WritingStyle.swift`: font, style, and outline controls.
- `Sources/QuillCore/ThemePalette.swift`: the themes' colors and every dimmed-text and highlight color the editor draws, as numbers, with the WCAG contrast math. `scripts/check-contrast.swift` measures them.
- `Sources/Quill/AccessibilitySupport.swift`: whether VoiceOver or Full Keyboard Access is on, spoken announcements, and the Reduce Motion and Reduce Transparency helpers.
- `Sources/QuillCore/MarkdownSyntax.swift`: source highlighting spans, chapter outline, and formatting exit logic.
- `Sources/QuillCore/ListNumbering.swift`: numbered lists counting themselves again after an item is added, removed, pasted, or moved. `scripts/check-list-numbering.swift` checks it.
- `Sources/Quill/WorldSidebar.swift`: writing desk with file browser and outline.
- `Sources/Quill/NativeEditor.swift`: visual overlays, text behavior, context menu, and shortcuts.
- `Sources/QuillCore/NotebookPage.swift`, `Sources/Quill/NotebookRules.swift`: notebook mode, its measurements and the ruled lines under the text. `scripts/check-notebook.swift` checks the measurements, and `scripts/check-editor.swift` checks that text rests on the rules.
- `Sources/Quill/EditorStyling.swift`: Markdown styling, name highlights, sentence colors, and prose suggestions in the editor, restyling only the lines you edit.
- `Sources/QuillCore/IncrementalStyling.swift`: how much of the text an edit needs restyled.
- `Sources/Quill/QuillApp.swift`: document handling, settings, and interface.
- `Sources/Quill/ScrivenerReader.swift`, `Sources/Quill/ScrivenerImport.swift`, `Sources/Quill/ScrivenerImportView.swift`: File → Import Scrivener Project…. The reader turns a Scrivener 3 or 2 project into memory without changing it; the importer plans the Fiction Project (what goes where, under which names) and writes it as a new folder; the view is the preview sheet. The format notes are in `docs/scrivener-format.md`.
- `Sources/Quill/FictionProjectOpener.swift`: File → Open Fiction Project…, which shows a project from anywhere on the desk for the session. `RecentFiles.swift` also keeps the recent-projects list behind the desk's Recent Projects section and File → Open Recent Project.
- `Tests/QuillCoreTests`: Unicode and Markdown-protection checks.
- `Tests/Fixtures/Scrivener`: small hand-built Scrivener projects, with invented text, for `scripts/check-scrivener.swift`.
- `Assets/LOGO.md`: how the logo was made with Codex, the logo files, and how `scripts/build-icon.sh` fits the icon to the macOS grid; the icon is packaged with the app.

Apple references: [document-based apps](https://developer.apple.com/documentation/swiftui/building-a-document-based-app/) and [native grammar checking](https://developer.apple.com/documentation/appkit/nstextview/isgrammarcheckingenabled).

`sh scripts/build-preview.sh` builds a separate **Sable Markdown Writer Preview.app** with its own preferences and a copy of the sample project. Its `QUILL_PREVIEW` fixture setup is excluded from the normal app, allowing UI checks without closing an existing draft. Normal app updates take effect after saving work and restarting Sable.

`sh scripts/build-light.sh` builds **Sable Lightweight.app**, a plain Markdown editor made from the same code without the writing desk, Fiction Projects, or story tools. It has its own releases (tagged `lightweight-v…`) and its own update feed; see CONTRIBUTING.md for how the two apps share code, and [the release guide](UPDATES.md#sable-lightweight-releases).

## An iPad edition

For an iPad edition, reuse `QuillCore` and the document model, add a UIKit text view and document-browser target, keyboard commands, and platform-specific spelling/review menus. The current package and editor are Mac-only; building and testing the iPad app requires full Xcode.
