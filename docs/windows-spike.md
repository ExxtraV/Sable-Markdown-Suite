# Windows experiment

_Written by Claude Code._

Sable is a Mac app. This is a spike to learn whether a Windows edition could share code with it, as a second app in
this repo the way Sable Lightweight does, rather than as a fork.

## What it checks

The "Windows experiment" workflow (`.github/workflows/windows-spike.yml`) runs on a GitHub Windows runner with the
official Swift for Windows toolchain. It is separate from "Build and check", so it never blocks a Mac change.

1. Builds QuillCore and runs its tests. QuillCore is Foundation only, so this is expected to pass.
2. Builds (as a `QuillLogic` target, only when `SABLE_WINDOWS_LOGIC` is set) the logic that lives in the Mac app target but imports only Foundation: fiction projects, revisions
   and snapshots, safe file writing, project search, Scrivener import, writing goals and history, and the rest of the
   list in the workflow. This step is informational. Its job summary names the files that don't compile on Windows,
   which is the list of things a Windows edition would have to replace.

## How the package changes on Windows

`Package.swift` has a Windows branch that declares only QuillCore and its tests. The Mac app and Sparkle aren't part
of it. The Mac branch is unchanged.

Sentence structure coloring uses Apple's NaturalLanguage framework, which Windows doesn't have. On Windows it tags no
words for now.

## Known gaps

- Inline Markdown in the reading view and export (`MarkdownDocument.runs`) uses `AttributedString(markdown:)`,
  Apple's own parser, which Foundation on Windows doesn't have. On Windows those runs stay plain text for now; a
  Windows edition needs its own inline parser.
- `SafeFile` reads and writes through `NSFileCoordinator`, which Foundation on Windows doesn't provide. A Windows
  edition needs its own safe-write path with the same guarantees (write to a temporary file, then replace).
- The editor, every view, the ambient themes, PDF export and updates are Mac only. Windows would use WinUI for the
  interface and WinSparkle for updates.
