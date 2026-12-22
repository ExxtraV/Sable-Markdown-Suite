# Windows experiment

_Written by Claude Code._

Sable is a Mac app. This began as a spike to learn whether a Windows edition could share code with it, as a second app
in this repo rather than as a fork. It can, and `Windows/` is now an early Sable Lightweight for Windows. Nothing here has
been released.

## What it checks

The "Windows experiment" workflow (`.github/workflows/windows-spike.yml`) runs on a GitHub Windows runner with the
official Swift for Windows toolchain. It is separate from "Build and check", so it never blocks a Mac change.

1. Builds QuillCore and runs its tests.
2. Builds 16 files of logic that live in the Mac app target but import only Foundation, as a `QuillLogic` target that
   exists only when `SABLE_WINDOWS_LOGIC` is set. This step is informational: the job stays green when it fails, and
   the job summary names the files with errors. `ScrivenerImport` is left out because it depends on `ScrivenerReader`,
   which reads RTF with AppKit.
3. Builds Sable Lightweight (below), runs its self-test, and uploads it as the `sable-lightweight-windows` artifact.

## Sable Lightweight for Windows

One window for one Markdown file at a time: New, Open, recent files, Save, live styling, the Format commands, Find,
paragraph focus, reading mode, full screen, a toolbar, a settings window, and the themes that are only paper and ink. It
has no projects or story tools. An installer, an app icon, and updates are still to come.

- `CSableWin` is the Win32 side, in C: a RichEdit control, the menus, the find bar, dialogs, and safe file replacement.
  It knows nothing about Markdown. It needs no dependency beyond Windows itself.
- `controls.c` draws the toolbar and the settings window. Both are made of real Windows buttons, so the keyboard reaches
  them (F6 for the toolbar) and a screen reader names them. The toolbar waits out of sight until the pointer nears the top
  edge, as on the Mac, unless it's told to stay or a screen reader is running. In full screen it also holds the menus.
- Reading mode is a second control over the first, filled by `Reader.swift` from the blocks the Mac app uses. The document
  and its undo history are never touched. Links open only for http, https, and mailto addresses.
- `Commands.swift` lists every menu item and shortcut. `Settings.swift` keeps the look, the window's place, and the
  last eight files in `%APPDATA%\Sable Lightweight\settings.json`.
- When another program changes the open file, coming back to the window shows the new version, unless there is unsaved
  writing; then saving asks first.
- Ctrl+B and Ctrl+I add or remove bold and italic by the Mac editor's rules. Zoom runs from 65% to 200%, with
  Ctrl+scroll, Ctrl+plus, Ctrl+minus, and Ctrl+0 to reset, and the text column scales with it so lines keep their length.
- `SableWin` is the Swift side. QuillCore finds the spans and decides how much to restyle, as on the Mac.
- `"Sable Lightweight.exe" --self-test report.txt` drives the real window with keyboard messages and checks styling,
  undo, lists, saving byte for byte, and speed. CI runs it from the packaged folder without Swift on the PATH.

Saving writes a new file beside the old one and swaps it in. A file the editor can't write back exactly (mixed line
endings, null bytes) opens for reading only.

RichEdit places the cursor before the line is restyled, so `place_cursor` in `host.c` puts it back afterwards. Without
that it sat inside the word when a line became a header.

Scrolling leaves half a window of room under the last line, like the Mac app's default. RichEdit has no setting for that, so
the room is spacing after the last paragraph, set in `host.c` and never saved. While typing it shrinks to what already
shows below the line (at least 84 points), because RichEdit would otherwise scroll the page to fit all of it.

On GitHub's runner a keystroke in the middle of a 100,000-word file took about 5 to 7 ms depending on the run, painting included. Only characters
whose look changed are repainted. `Editor` hands
QuillCore a copy of just the lines being restyled, because Foundation on Windows is expected to convert the whole text
for each regular-expression search. The cost of passing the whole manuscript, as the Mac editor does, hasn't been measured.

## What is behind the words

`backdrop.c` draws the paper, the shading toward the edges (every dark theme has it, as on the Mac), and the haze and
drifting lights of Arcane, Starfall, and Cosmic, in a window under the page. The page is a layered window whose paper color
is clear, so the backdrop shows between the letters. Windows only allows that inside another window when the program's
manifest names Windows 10, so the build puts `Windows/SableWin.manifest` into the program. Without it the page is plain.
Clear parts also let the pointer through, so the backdrop hands clicks and scrolling back to the page.

The lights move about 30 times a second, and only the spots that changed are redrawn. They stop when another program
comes forward, when the window is minimized, and when Windows is set to show no animations.

Gradual paragraph focus colors only the lines within about twenty lines of the paragraph being written. A numbered list
that counts itself again is a second change to the document, so `Editor.step` undoes or redoes both at once.

## How the package changes on Windows

`Package.swift` has a Windows branch that declares only QuillCore and its tests (plus `QuillLogic` when asked), and Sable
Lightweight for Windows. The Mac app and Sparkle aren't part of it. The Mac branch is unchanged.

Sentence structure coloring uses Apple's NaturalLanguage framework, which Windows doesn't have. On Windows it tags no
words for now.

## Known gaps

- Coloring the menus to match the theme relies on undocumented Windows messages. If a later Windows drops them, the
  menu bar goes back to its usual light look and still works.
- Bold, italics, and links in reading mode come from the editor's own spans on Windows (`MarkdownRuns.swift`), because
  Apple's parser isn't there. A test compares the two on a Mac. HTML entities such as `&amp;` stay as typed.
- Left out of the settings for now: curly quotes as you type, sentence colors, words to cut, the
  writing goal, and placing the toolbar on a side.
- `SafeFile` uses `NSFileCoordinator`, `FileManager.trashItem` and `fsgetpath`, none of which exist on Windows. A
  Windows edition needs its own version with the same guarantees.
- `FictionProject` uses `FolderCreation` and `FolderMove`, which live in `FolderBrowser.swift` beside the SwiftUI
  sidebar. They need a file of their own. Two closures also need an explicit `self`.
- `BugReport` reads the Mac model with `sysctlbyname`.
- The other 13 logic files report no compile errors, but nothing has run them on Windows yet.
- The writing desk, every other view, PDF export and updates are Mac only. Updates on Windows would need something like
  WinSparkle.
