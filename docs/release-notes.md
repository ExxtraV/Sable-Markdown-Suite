Sable Markdown Writer 1.0.2 is a small update that fixes a second Sable window lagging.

**Fixed**

- **A second window no longer lags.** If Sable was already open and you opened another Markdown file from Finder, the new window could stutter badly while you typed. Each window kept telling Sable that its own file was the one you opened last, twice a second, so two windows took turns correcting each other without end. With the Recent tab turned on, every one of those corrections made both windows rebuild themselves. Now only the window you're working in records itself, so having two files open costs nothing extra.

**Good to know**

- Sable isn't notarized by Apple yet, so a fresh download needs **Open Anyway** in System Settings → Privacy & Security the first time; the README's Install section walks through it, and has a one-line Terminal route too.

_Release notes written by Claude Code._
