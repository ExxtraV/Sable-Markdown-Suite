# Sable in detail

_This page is written by Claude Code._

The full reference for what Sable Markdown Writer does and how each part behaves. For a gentler tour, open the [Sable Guide](Sable%20Guide.md). To install Sable, see the [README](../README.md#install).

## Using Sable

Open `build/Sable Markdown Writer.app` after building. Use File → New or File → Open. Choose an existing UTF-8 `.md`, `.markdown`, `.mdown`, `.mkd`, `.mkdn`, `.mdwn`, or `.txt` file from your Mac or iCloud Drive. File → Save writes plain Markdown; prose overlays are never serialized. File coordination and document saving use Apple's SwiftUI `DocumentGroup` and `FileDocument`.

### Open any Markdown file, with or without a writing folder

A writing folder is optional. You can use Sable as a calm Markdown editor for single files:

- **Open a file from anywhere.** Finder's Open With → Sable, File → Open Markdown File… (⌘O), File → Open Recent, dragging a file onto the Dock icon, or dragging it onto the window all work. The file's own folder need not be a writing folder, and the writing folder is never changed.
- **Make Sable the default app for Markdown, if you want.** Settings → General → Markdown files shows which app opens Markdown files now and has a **Make Sable the Default for Markdown** button; macOS asks you to confirm. Plain text (`.txt`) is a separate button, also off by default. Sable never changes either by itself and registers as an alternate handler only. To switch back, select a Markdown file in Finder, choose File → Get Info, pick another app under Open with, and click Change All.
- **No writing folder needed.** First launch offers **Just Open a File** and **Explore a Sample Project** beside choosing a folder, and a window opened on a file from Finder skips setup. With no writing folder, the writing desk shows the open file's own folder. Settings → General → Writing folder chooses one later, or stops using it; that only makes Sable forget the folder, and no file is touched.
- **A file outside the writing folder.** The desk keeps showing the writing folder and adds one quiet line: the file is in another folder, with **Show Folder**. That shows the file's folder, or its whole Fiction Project, for this session only, with a **Back to** link; the saved writing folder never changes.
- **An optional Recent tab.** Settings → General → Writing desk turns on a **Recent** tab in the desk with the files you have open, newest first. It is off by default, recorded only while on, and turning it off forgets the list.
- **A desk that steps back while you type.** After a few seconds of steady typing the writing desk fades almost away in place, so the page never shifts, and it comes back the moment you move the mouse. Turn it off in Settings → General → Writing desk or the View menu.
- **The same protections everywhere.** Safe saving, the moved-to-Trash or deleted notice with **Put Back**, and snapshots work from the open file itself, wherever it lives. A snapshot of a file outside a writing folder is kept in a hidden `.sable-revisions` folder beside it, and only when you save one.

The writing surface now displays bold, italic, combined emphasis, headings, links, quotes, lists, inline code, fenced code, and strikethrough. Markdown markers remain visible in a subdued color. Fonts and visual attributes never become part of the saved text. Supported web/mail links have native link attributes.

Text is centered in a 680-point column by default, including in a maximized window. Settings lets you change the width and text size. A two-finger horizontal swipe or the sidebar button (⌃⌘S) toggles the writing desk. Its outline options let you choose Chapters, Episodes, Scenes, Outline, or any custom label and filter to one heading level. Labels and filters are shared across documents and do not rename your actual headings. Inside a Fiction Project the desk opens on **Manuscript** instead: only your chapters, including those in folders inside Manuscript, with the open chapter's headings beneath it. The rest of the project is on the **Files** tab, and **View → Look Up in Your World…** (⌃⌘L) opens a character, place, or note as a card without leaving the page.

The Files section's menu → Choose Writing Folder opens a persistent folder browser for Markdown and text files. Click folders to expand or collapse nested contents inline. Use the up arrow to return, and click a file to switch the active document. Sable asks macOS to save, discard, or cancel when the active document has unsaved edits, then opens the selected file in the same writing window. Automatic window tabs are disabled. The menu also refreshes the listing or returns to the root folder. Search filters loaded, visible file rows and outline headings. Folder listings refresh manually; recursive full-text search is not implemented. Hidden files, symlinks, and packages are excluded.

Any Markdown file in the writing folder can be opened beside the active document from its context menu. The split pane begins in a clean formatted reading view. Edit enables in-place Markdown editing beside the draft; Read returns to the formatted view. The secondary document saves separately and closes with the split pane. It is general-purpose, separate from Fiction Project cards, which already support characters, locations, and world notes.

Move the pointer to the top edge to reveal the quiet toolbar. Its Aa button opens font and style controls: six presets (Everyday / Georgia, Literary / Charter, Classic / Baskerville, Science fiction / Menlo, Manuscript / Courier New, Handwritten / Bradley Hand), a custom installed-font choice, size, page width, line spacing, and twelve themes (Graphite, Midnight, Chalk, Forest, Obsidian, Arcane, Starfall, Cosmic, Fireplace, Parchment, Paper, Mist). Styles are shared across documents; Markdown itself is unchanged. Some installed fonts do not include bold or italic faces, so available styles depend on the font.

Notebook lines (**Ruled notebook lines** in Writing Style, or **View → Notebook Lines**; off by default) rule the page behind the text and draw a red margin line, on any theme and with any font. Every line of text is the same height with its baseline just above a rule. Headings keep their full size: one too tall for a single ruled line takes up two. The line spacing setting moves the rules apart. A blank line in your Markdown is an empty ruled line. The rules are drawn on screen only: they are not in the file, exports, Reading Mode, or the pane beside your draft. In a font with no italic of its own, such as Bradley Hand, italics are shown by leaning the letters, and bold by drawing them thicker where there is only one weight.

Paragraph focus (target icon, ⇧⌘F) dims text outside the paragraph containing the cursor. It follows clicking, keyboard navigation, and typing. Paragraphs are separated by blank lines; soft line breaks stay in the same paragraph. Focus is per writing window and never modifies text.

A session goal shows net words added since the document window opened. Set the goal in Settings, or set it to 0 to hide it. This is a per-window session count, not a daily history or a cross-device statistic.

An optional goal with a deadline, such as 50,000 words in November, is off until you turn on "Track a goal with a deadline" in Settings → General, beside the daily writing record. It shows words so far, an even pace line, what today needs for the goal to finish on time, and days left, charted over the goal's dates. It counts only words you add, never subtracts for deletions, and has no streaks, badges, or notifications. A small "1,204 / 1,667 today" can sit beside the session goal in the footer (off by default). One goal is active at a time, and clearing it keeps your writing record. It is stored on this Mac only, like the record.

**File → Import Scrivener Project…** reads a Scrivener 3 or Scrivener 2 project (`.scriv`) and makes a new Fiction Project from it: the manuscript as chapter files with scene breaks, character and location sheets as cards, research as notes, and synopses, statuses, labels, and keywords kept in each file. Scrivener footnotes become Markdown footnotes at the end of each chapter, and comments and inline annotations become notes to yourself where they were. A preview shows the counts and lets you choose where each top-level binder item goes before anything is written; pictures, PDFs, and web pages are copied across and listed in `Import Report.md`. The Scrivener project is only read, never changed.

Export (**Export** at the bottom of the desk, ⇧⌘E, or File → Export This Document…) makes one PDF, EPUB, Word, or Markdown file. In a project with more than one book, the menu beside **Chapters** takes the chapters from another folder instead of Manuscript. The Manuscript and Book looks are starting points, and a compact **Layout** section adjusts them: headings left or centered; a title page on or off, left or centered; the font, size, and line spacing (single, 1.5, or double); margins; and page numbers and a running header. PDF and Word follow every choice; EPUB follows the heading and title page alignment, since an e-reader sets its own type and pages. A Fiction Project keeps its layout in its `.sable-project.json` marker, and exports of a single document share one remembered layout.

The toolbar toggles prose suggestions. A light strikethrough marks words you may want to cut; the underlying text is unchanged. Right-click a suggestion to remove it explicitly or stop flagging that word. Settings lets you edit the comma-separated word/phrase list and font size. Ignoring a word updates this list for all documents.

macOS checks spelling and basic grammar. Right-click flagged text for available corrections. Automatic spelling replacement is disabled to protect intentional fiction wording and invented names. Availability and quality of grammar suggestions depend on macOS and language.

Optional sentence coloring highlights nouns, verbs, adjectives, adverbs, and pronouns using macOS Natural Language locally. These are estimates, particularly for invented names, and are shown in source mode only. Color selections never alter your text.

| Shortcut | Action |
| --- | --- |
| ⌘B | Wrap/unwrap selection in bold markers |
| ⌘I | Wrap/unwrap selection in italic markers |
| ⌘K | Insert Markdown link and select its URL |
| ⇧⌘H | Insert level-two heading at start of line |
| Tab or Escape | Move past closing formatting marks when the caret is at the end of a formatted run; also exit a link URL |
| Return | Move past closing formatting marks and insert a newline |
| ⌘\ | Leave formatting (same behavior as Tab) |
| ⌃⌘S | Toggle the writing desk sidebar |
| ⌃⌘1 / ⌃⌘2 | Draft / World (Fiction Projects) |
| ⌃⌘L | Look up a character, place, or note (Fiction Projects) |
| ⇧⌘F | Toggle paragraph focus |
| ⌘F | Find in manuscript |
| ⌘Z | Undo text changes |
| ⌘S | Save |
| ⌘, | Settings |

### Accessibility

Sable is built to work with VoiceOver, with the keyboard alone, and with the system's display settings. Every control has a name, toolbar tools you switch on and off report On or Off, and the desk, cards, Story Timeline, and writing record have spoken summaries. Anything that appears only when the pointer hovers is also a VoiceOver action, and the drag-to-reorder lists (Customize Tools, the Manuscript tab) have keyboard and VoiceOver equivalents. Every sheet and popover closes with Escape. With VoiceOver or Keyboard navigation on, the toolbar stays in view instead of auto-hiding, and the writing desk doesn't fade while you type. Increase Contrast brightens dimmed text and gives a flat page, Reduce Transparency makes panels solid, and Reduce Motion turns off animation, particles, and the name shimmer. Every theme's text, dimmed Markdown symbols, paragraph-focus dimming, and name and sentence colors are measured against WCAG contrast limits by `scripts/check-contrast.swift`. [CONTRIBUTING.md](../CONTRIBUTING.md) lists the conventions and has a short manual VoiceOver test for anyone changing the interface.

## Everyday details

- First launch opens a blank document and asks you to choose or create a writing folder, to just open a file, or to explore a sample project. **Not Now** closes the sheet and Sable asks again next time. Cloud folders are recommended; normal files elsewhere remain supported, and no folder is required.
- Setup can include an editable **Sable Guide.md**. Open it again from Help; existing guide edits are never overwritten.
- **Help → Report a Bug…** opens a small window for what happened and the steps, with an optional line of Sable, macOS, and Mac model details shown exactly as they would be included. **Open in GitHub** opens a bug report in your browser with those words filled in; nothing is sent from Sable, and the end of a very long report is cut with a note to fit the link. If Sable crashed in the last seven days, **Show Latest Crash Report** displays it for you to review and copy, and it is read only when you click. **Help → Send Feedback or Ideas** opens GitHub Discussions' Ideas category.
- In the writing desk, categories (School, Work, Hobbies…) are ordinary folders at the top of your writing folder, so Finder, iCloud, and your other Macs see the same grouping. A small hidden file inside, `.sable-category.json`, holds the category's color and place in the order. Make one from the **+** above the list, then drag folders or files onto its heading to move them inside, or hover the heading and use its **+** (or Control-click it) for **New Markdown File** or **New Folder**, which are made inside it. **Turn into Regular Folder** stops a folder being a category and moves nothing. Categories made in a 1.0 beta lived only in Sable's settings; Sable offers once to turn them into folders, saving a snapshot of every file that moves first. Category headings and the **Fiction Projects**, **Folders**, and **Files** headings fold with a click and stay folded until you open them again.
- Writing Style includes Graphite, Midnight, Chalk, Forest, Obsidian, Arcane, Starfall, Cosmic, Fireplace, Parchment, Paper, and Mist themes.
- Zoom with Command-Plus/Minus, reset with Command-0, pinch the trackpad, or hold Command and turn a mouse wheel (5% per notch, 65%–200%). Pinch zoom can be disabled in Writing Style.
- Move the pointer to the top edge to reveal the toolbar. Reading mode, focus, sidebar, styling, and sentence colors remain available from the View menu.
- The footer shows save state. Explicit saves through the editor show completion time; cancellation never reports success. “Saved” refers to the local file, not a cloud-sync confirmation.
- The sentence-color crash is addressed by preventing AppKit's shared color panel from modifying the plain-text manuscript and ignoring text-change notifications with unchanged content.

## Current limits

Validation covers release builds, prose checks, Markdown checks, folder-listing checks, and native-editor checks. Native checks include focus tracking/clearing, font changes, source preservation, margins, Unicode, and formatting exits. The focused workflow also exercises first-run folder setup, saving and canceling a first save, sentence-color settings, and the parallel reading surface. Cross-device iCloud syncing remains untested.

Sable is under active development for macOS; there is no cross-platform release yet. Prose review uses an editable list, not semantic judgment: a flagged word is not necessarily needless. The lightweight matcher excludes common fenced code, inline code, YAML front matter, URLs and inline link destinations; it is not a complete Markdown parser. The source highlighter is also a lightweight grammar, not a full CommonMark renderer; complex nesting and footnotes do not have a rich rendered view there. Source mode retains Markdown markers; the Play button (⇧⌘R) switches to a formatted reading view. This reading view supports headings, emphasis, links, nested lists, quotes, code, tables, and images (shown with captions), but is not a full CommonMark renderer. Word counts split at white space and leave out front matter, `<!-- -->` notes, and bare punctuation such as `---` or `#`. Large-manuscript performance is not yet benchmarked.

iCloud access uses the system file picker and ordinary files, with no custom cloud database. Actual cross-device sync and conflict behavior still need testing with your iCloud account.

## In-app updates

The app now includes Sparkle, a Check for Updates menu item, and automatic-check settings. The public feed and signing key are configured in UpdateConfig.json; checks require a published release to succeed. Installation is manual. Settings → General has a **Get beta updates** option (off by default) for the occasional rougher build published ahead of a stable release. The GitHub workflow prepares Sparkle-signed community draft releases by default (stable, or beta pre-releases only opted-in users receive), with an optional Apple-notarized mode; pushing code does not release an update. See [the setup and release guide](UPDATES.md). The GitHub signing secret and an end-to-end install/relaunch test are still required before relying on updates.
