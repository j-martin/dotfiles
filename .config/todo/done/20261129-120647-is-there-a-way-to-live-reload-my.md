---
type: shell
---

- [x] Is there a way to live reload my shell config in my terminals when those files change?
  - Yes: each zsh writes a marker when it loads `~/.config/shell`, and a `precmd` hook (`__shell_reload_if_changed`, `functions/shell`) re-sources `base` before the next prompt when a file of `base`, `functions/` or `aliases/` is newer, saying which. The check is pure zsh, without a subprocess; removed functions and aliases stay until a new shell.
