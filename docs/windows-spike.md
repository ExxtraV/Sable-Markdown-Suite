# Windows experiment

_Written by Claude Code._

Sable is a Mac app. This is a spike to learn whether a Windows edition could share code with it, as a second app in
this repo the way Sable Lightweight does, rather than as a fork.

## What it checks

The "Windows experiment" workflow (`.github/workflows/windows-spike.yml`) runs on a GitHub Windows runner with the
official Swift for Windows toolchain. It is separate from "Build and check", so it never blocks a Mac change.

1. Builds QuillCore and runs its tests.
2. Builds 16 files of logic that live in the Mac app target but import only Foundation, as a `QuillLogic` target that
   exists only when `SABLE_WINDOWS_LOGIC` is set. This step is informational: the job stays green when it fails, and
   the job summary names the files with errors. `ScrivenerImport` is left out because it depends on `ScrivenerReader`,
   which reads RTF with AppKit.
3. Builds the editor test (below), runs its self-test, and uploads it as the `sable-editor-test` artifact.

## The editor test

`Windows/` holds one bare window for judging how typing feels: open, live Markdown styling, Return in lists, and save.
It isn't a Sable release and has no projects, themes, or story tools.

- `CSableWin` is the Win32 side, in C: a RichEdit control, the menu, dialogs, and safe file replacement. It knows
  nothing about Markdown. It needs no dependency beyond Windows itself.
- Ctrl+B and Ctrl+I add or remove bold and italic by the Mac editor's rules. Zoom runs from 65% to 200%, with
  Ctrl+scroll, Ctrl+plus, Ctrl+minus, and Ctrl+0 to reset, and the text column scales with it so lines keep their length.
- `SableWin` is the Swift side. QuillCore finds the spans and decides how much to restyle, as on the Mac.
- `Sable editor test.exe --self-test report.txt` drives the real window with keyboard messages and checks styling,
  undo, lists, saving byte for byte, and speed. CI runs it from the packaged folder without Swift on the PATH.

Saving writes a new file beside the old one and swaps it in. A file the editor can't write back exactly (mixed line
endings, null bytes) opens for reading only.

RichEdit places the cursor before the line is restyled, so `place_cursor` in `host.c` puts it back afterwards. Without
that it sat inside the word when a line became a header.

Scrolling leaves half a window of room under the last line, like the Mac app's default. RichEdit has no setting for that, so
the room is spacing after the last paragraph, set in `host.c` and never saved. While typing it shrinks to what already
shows below the line (at least 84 points), because RichEdit would otherwise scroll the page to fit all of it.

On GitHub's runner a keystroke in the middle of a 100,000-word file took 5 to 7 ms depending on the run, painting included. Only characters
whose look changed are repainted. `Editor` hands
QuillCore a copy of just the lines being restyled, because Foundation on Windows is expected to convert the whole text
for each regular-expression search. The cost of passing the whole manuscript, as the Mac editor does, hasn't been measured.

## How the package changes on Windows

`Package.swift` has a Windows branch that declares only QuillCore and its tests (plus `QuillLogic` when asked), and the
editor test. The Mac app and Sparkle aren't part of it. The Mac branch is unchanged.

Sentence structure coloring uses Apple's NaturalLanguage framework, which Windows doesn't have. On Windows it tags no
words for now.

## Known gaps

- Inline Markdown in the reading view and export (`MarkdownDocument.runs`) uses `AttributedString(markdown:)`,
  Apple's own parser, which Foundation on Windows doesn't have. On Windows those runs stay plain text for now; a
  Windows edition needs its own inline parser.
- `SafeFile` uses `NSFileCoordinator`, `FileManager.trashItem` and `fsgetpath`, none of which exist on Windows. A
  Windows edition needs its own version with the same guarantees.
- `FictionProject` uses `FolderCreation` and `FolderMove`, which live in `FolderBrowser.swift` beside the SwiftUI
  sidebar. They need a file of their own. Two closures also need an explicit `self`.
- `BugReport` reads the Mac model with `sysctlbyname`.
- The other 13 logic files report no compile errors, but nothing has run them on Windows yet.
- The editor, every view, the ambient themes, PDF export and updates are Mac only. Windows would use WinUI for the
  interface and WinSparkle for updates.
