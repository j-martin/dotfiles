---
type: nailgun
---

- [x] Cmd+click in Herdr doesn't seem to work to open files in my editors.
  - Likely fixed, to confirm: `~/.bin/editor` brought Emacs forward with `osascript`, which needs an Automation permission Herdr lacks, so files opened behind other windows; it now uses `open -a Emacs`. Paths `link.js` cannot resolve went to the missing `Editor.app`'s fallbacks (TextEdit, Xcode, Obsidian), now Nailgun.app.
