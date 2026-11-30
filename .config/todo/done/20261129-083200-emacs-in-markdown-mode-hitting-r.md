---
type: emacs
---

- [x] emacs, In Markdown mode, hitting return in a task (`- [ ] ...`) should create a new task (same prefix).
  - `jm/markdown-task-return` on RET in `markdown-mode-map` (`~/.spacemacs.d/configuration.org`): at the end of a task it starts an unchecked one with the same indent and bullet, on an empty task it removes the bullet, elsewhere it is markdown's usual return.
