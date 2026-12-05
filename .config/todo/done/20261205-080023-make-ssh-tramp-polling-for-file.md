---
type: nailgun, snippets
---

make ssh tramp polling for file change and auto reload the file

## Done

The `Tramp` section of `~/.spacemacs.d/configuration.org` turns on `auto-revert-mode` for remote files (`find-file-hook`, `jm/auto-revert-remote-file`), with `auto-revert-remote-files` and a 3 s `auto-revert-interval`, so a file opened over ssh is polled and reloaded when it changes there (never when it has unsaved changes). Local files are unchanged (`global-auto-revert-mode` stays off). Takes effect on the next Emacs start.
