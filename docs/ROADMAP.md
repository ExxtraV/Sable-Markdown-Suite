# Sable Markdown Writer roadmap

First priority: a dependable Markdown editor that keeps writers focused on one page, with safe saves, accessible shortcuts, calm themes, and ordinary files users control.

## Phase 0: Trustworthy (done in 0.10.0)

- Docs that match what's actually shipped.
- Long-document performance (large manuscripts, large writing folders).
- A beta update channel, separate from the stable Sparkle feed.
- Data safety: safer saves, and clearer recovery when something goes wrong.

## Phase 1: 1.0 (done in 1.0.0)

- ~~A monthly word goal, alongside the existing per-window session count.~~ Done in 1.0.0-beta.1, as a goal with any start and end dates, including a November preset.
- ~~Scrivener import.~~ Done: File → Import Scrivener Project… reads Scrivener 3 and Scrivener 2 projects. Done in 1.0.0-beta.3.
- ~~Scrivener import follow-ups: Scrivener footnotes and comments carried over, and hidden notes left out of word counts.~~ Done in 1.0.0-beta.4.
- ~~Numbered lists that renumber themselves when an item is added or removed.~~ Done in 1.0.0-beta.4.
- ~~Fix: switching between Reading Mode and editing keeps your place.~~ Done in 1.0.0-beta.3.
- ~~Writing desk: add a folder or file inside a category, and fold the Folders and Files sections.~~ Done in 1.0.0. Categories now hold files as well as folders, and the Fiction Projects heading folds too.
- ~~Writing desk: categories as real folders, so Finder, iCloud, and other Macs see them.~~ Done in 1.0.0. Categories from a beta are converted once, with confirmation and a safety snapshot.
- ~~A quieter writing desk while you type: after a few seconds of steady typing, it fades to a faint ghost in place, so the page never shifts, and comes back the moment you move the mouse.~~ Done in 1.0.0. On by default, with a switch in Settings → General → Writing desk and the View menu.
- ~~A sample project new users can open immediately.~~ Done in 1.0.0-beta.2.
- ~~Accessibility pass (VoiceOver, keyboard navigation, contrast).~~ Done in 1.0.0-beta.2.
- ~~Report a Bug, built into the app.~~ Done in 1.0.0-beta.2.
- ~~Fixes: renaming a file inside Sable no longer shows the "deleted outside Sable" notice, and desk rows can be dragged from anywhere on the row.~~ Done in 0.10.1.
- ~~New folders inside folders from the writing desk.~~ Done in 0.10.1.
- ~~Two new themes: a deep-blue fantasy theme and another light theme.~~ Done in 1.0.0-beta.3, as Starfall and Mist.
- ~~Export layout options: left or centered headings, title page, font, spacing, margins, and page numbers for PDF and Word.~~ Done in 1.0.0-beta.1.
- ~~Open any Markdown file without setting up a writing folder, and, if you choose, make Sable the default app for Markdown files.~~ Done in 1.0.0-beta.1.

## Phase 2: Story tools

- Card links between manuscript text and character/location/world-note cards.
- Scene status.
- Chapter synopses in the Manuscript tab.
- A relationships view.
- Manuscript insights.
- An in-story timeline.
- Margin comments.
- Paper proofs: print a draft with a number beside each paragraph, mark it up by hand, then type a number in Sable to go to that paragraph, even after the draft has changed.
- Print-ready PDF.
- Footnotes: insert and renumber while writing, show in Reading Mode, and export as real footnotes.
- Page view: see writing as printed pages, add page breaks, and optionally show a page count.
- Export presets, including MLA and APA student papers.
- Later, on the Mac first: a character height chart, for seeing at a glance who looks up at whom. Each character stands as a plain silhouette, made from a build and an outfit (a slight build in a tailcoat, say) or from your own image. Drag a figure to set its height, which is saved as a line in the character's card, and click it to open the card. It gets its own workspace, away from the writing page, and does nothing but height, so you can check it and get back to writing.

## Phase 3: Wider reach

- Localization.
- Shareable themes.
- Shortcuts and Spotlight integration.

## Phase 4: Exploring

- A study-focused version of Sable for coursework (academic export, sources, and assignment notes), sharing Sable's code. Not decided yet.

Everything below needs a paid Apple developer membership, so these are someday items, not plans. Until then, releases are community builds: signed for updates, not notarized.

- Apple notarization, so first launch no longer needs the one-time Open Anyway approval.
- A Mac App Store version at a small price, for the convenience of App Store installs and to help cover Apple's yearly developer fee. It would have the same features; downloading from GitHub or sablewriter.app is free.
- iPad and iPhone.

## Not planned

- Generative AI.
- Accounts or a cloud service.
- Real-time collaboration.
- Streaks.
