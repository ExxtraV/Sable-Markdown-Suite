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

## How the package changes on Windows

`Package.swift` has a Windows branch that declares only QuillCore and its tests (plus `QuillLogic` when asked). The Mac app and Sparkle aren't part
of it. The Mac branch is unchanged.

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
