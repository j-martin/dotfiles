---
type: emacs
---

when opening magit-status (e.g. cmd+g) make sure the status is up to date. We may already be doing that.

## Done

Already the case, nothing to change. `H-g` (`jm/magit-status-or-dotfiles`), `SPC g s` and `jm/magit-dotfiles` all go through `magit-status-setup-buffer` → `magit-setup-buffer-internal`, which calls `magit-refresh-buffer` every time, also when the status buffer already exists (checked in the installed magit, `magit-mode.el`). Only switching to an existing status buffer with a buffer command (`H-e`, `SPC b b`, `H-j`/`H-k`) shows it without a refresh (`g` refreshes it).
