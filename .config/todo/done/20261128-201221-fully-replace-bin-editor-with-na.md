---
type: nailgun
---

- [x] Fully replace `~/.bin/editor` with nailgun.
  - Gone: Nailgun.app runs or opens Finder's files itself, the Emacs module calls `emacsclient`, Herdr's `jm-open-file` and the shell aliases call `nailgun open`, which also takes several paths and `-` for stdin.
  - The `editor` setting of `nailgun.yaml` (default editor, editors by extension, their commands) drives `nailgun open <path> [line] [column]`, which `~/.bin/editor` now uses, so Finder, Herdr's cmd-click and Nailgun follow it.
