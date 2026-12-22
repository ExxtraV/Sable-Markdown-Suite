<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/banner-dark.webp">
    <img src="docs/images/banner-light.webp" alt="Sable Markdown Writer. The name stands out in a page of dimmed story text, beside the Sable logo: a sable asleep, curled nose to tail, with a fountain-pen nib tucked into its body." width="100%">
  </picture>
</p>

<p align="center"><b>Eliminate Distractions, Focus on Writing, Build Expansive Worlds.</b></p>

<p align="center">
  <a href="https://github.com/ExxtraV/Sable-Markdown-Suite/releases/latest"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/download-dark.webp"><img src="docs/images/download-light.webp" alt="Download for Mac" height="48"></picture></a>
</p>

<p align="center">
  Free and open source, for macOS 14 or later.<br>
  <a href="#install">How to install</a> · <a href="https://sablewriter.app">Website</a> · <a href="https://sablewriter.app/guide">Guide</a> · <a href="CHANGELOG.md">What's new</a>
</p>

## Why Sable

Sable aims to eliminate distractions to allow writers to focus on what they do best: write! While also providing the tools to create expansive tools, but only when you need them.

## Stay on the paragraph

Focus Mode helps you narrow in on your work and not wander off. Draw the eye to the paragraph you are writing.

<p align="center"><img src="docs/images/focus.webp" alt="Paragraph Focus in Sable: the paragraph being written is bright and the ones around it are dimmed." width="100%"></p>

Press <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>F</kbd> to dim everything except the paragraph you're in. The toolbar hides until you move the pointer to the top edge, and the writing desk fades while you type.

## Call up your world, then put it away

Summon your cast of characters, location information, or worldbuilding information when you need it, then minimize/dim it when it is no longer needed.

<p align="center"><img src="docs/images/cards.webp" alt="A character card for Mara, with her appearance and personality, open beside a chapter called The Crossing. Her name and the harbor's are colored in the text." width="100%"></p>

A **Fiction Project** is an ordinary folder of Markdown files, with character, location, and world cards. Tag a scene with who's in it and where it happens, and those cards are one click from the page.

## Make the page yours

<p align="center"><img src="docs/images/themes.webp" alt="One chapter shown across three of Sable's themes: Midnight, Paper, and Arcane." width="100%"></p>

Choose from various themes, five type styles or any font on your Mac, and your own size, page width, and line spacing. None of it is ever written into your text.

## Also in Sable

- **Plain files you own.** Everything is Markdown in ordinary folders. There's no account and no proprietary format.
- **Export** to PDF, EPUB, Word, or Markdown, one document or a whole manuscript.
- **Import from Scrivener** 3 or 2. The original project is only read, never changed.
- **Snapshots** of a file, so you can go back to an earlier version.
- **Goals without nagging.** Set a session goal, or a word count with a deadline. There are no streaks, badges, or notifications.
- **Built for VoiceOver and the keyboard,** with theme colors measured against WCAG contrast limits.

[Sable in detail](docs/features.md) covers the features in full, with the keyboard shortcuts, accessibility notes, and current limits.

## Two apps

<table>
  <tr>
    <td width="50%" valign="top" align="center">
      <img src="Assets/sable-icon-dark-1024.png" alt="" width="88"><br>
      <b>Sable Markdown Writer</b><br>
      The whole writing desk: Fiction Projects, cards, manuscript, and export.<br><br>
      <a href="https://github.com/ExxtraV/Sable-Markdown-Suite/releases/latest">Download</a>
    </td>
    <td width="50%" valign="top" align="center">
      <img src="website/brand/lightweight-icon.png" alt="" width="88"><br>
      <b>Sable Lightweight</b><br>
      The same editor and themes for opening, editing, and saving single files.<br><br>
      <a href="https://sablewriter.app/lightweight">Download and details</a>
    </td>
  </tr>
</table>

## Install

Download **Sable-Markdown-Writer.dmg** from the [latest release](https://github.com/ExxtraV/Sable-Markdown-Suite/releases/latest), open it, and drag Sable Markdown Writer onto the Applications shortcut.

Sable isn't notarized by Apple, which takes a paid developer membership, so macOS blocks the first launch. You let it through once, in one of two ways.

**The quick way: Terminal.**

1. Drag Sable Markdown Writer into Applications, as above.
2. Open **Terminal** (in Applications → Utilities, or search for it with ⌘Space).
3. Paste this line and press Return:

   ```sh
   xattr -dr com.apple.quarantine "/Applications/Sable Markdown Writer.app"
   ```

4. Open Sable from Applications as you would any other app.

The command removes the "downloaded from the internet" flag macOS puts on new downloads, so Gatekeeper doesn't stop the first launch. It changes nothing else, and it prints nothing when it works.

**Or approve it in System Settings.**

1. Open Sable from Applications. macOS says it can't verify the app; click **Done** (or **OK**).
2. Open **System Settings → Privacy & Security** and scroll down to Security. It says Sable Markdown Writer was blocked. Click **Open Anyway**, then confirm with your password or Touch ID.

Either way, only do this for a copy downloaded from the GitHub releases or the Sable website. After that, Sable opens normally, and updates installed from inside Sable don't need the approval again. Every update download is checked against Sable's own signing key. On macOS 14 you can instead Control-click the app in Applications, choose **Open**, then **Open** again. A Mac managed by an employer or school may not allow the exception. Never turn Gatekeeper off to run Sable.

## Price

Sable is free and open source, and free to download from GitHub or [sablewriter.app](https://sablewriter.app). If Sable comes to the Mac App Store, it may cost a small amount there, for the convenience of App Store installs and updates and to help cover Apple's $99 yearly developer fee. Every version has exactly the same features: nothing is held back or sold separately, and there are no subscriptions or in-app purchases.

## Build it yourself

Requires Apple Swift 6 tools (Xcode or Command Line Tools) and a macOS SDK. Sparkle is the only third-party dependency; SwiftPM downloads its pinned binary framework. Local editing needs no service keys. Community updates require a Sparkle signing key and public release feed; Apple signing is optional.

```sh
sh scripts/build-app.sh
swift test
```

The build script creates a locally ad-hoc-signed app in `build/`. Community builds can be shared without Apple notarization, with a first-launch approval step on macOS. Optional Developer ID signing and notarization are supported.

macOS remembers app icons. If the Dock or Finder still shows an old Sable icon after you rebuild or update, quit Sable and run `killall Dock Finder` (or log out and back in); if it still lingers, `sudo rm -rf /Library/Caches/com.apple.iconservices.store` followed by a restart clears the icon cache.

`swift test` requires Xcode's XCTest framework. See [CONTRIBUTING.md](CONTRIBUTING.md) for the standalone check commands that work with Command Line Tools alone, and for the full list of regression checks.

[Where to customize](docs/code-map.md) maps the source, and [the roadmap](docs/ROADMAP.md) shows what's next. Bug reports and ideas are welcome in [Issues](https://github.com/ExxtraV/Sable-Markdown-Suite/issues) and [Discussions](https://github.com/ExxtraV/Sable-Markdown-Suite/discussions).

## License

[MIT](LICENSE). Bundled Sparkle retains its own license notice.

The Sable Writer Suite and Sable Markdown Writer names and the Sable logo aren't covered by the MIT License. Forks are welcome under their own name and icon; see [TRADEMARK.md](TRADEMARK.md).

_This README is written by Claude Code, except the tagline, "Why Sable", and the opening lines of the Paragraph Focus and worldbuilding sections, which are the maintainer's own._
