---
type: shell
---

- [x] live-reload should check my private profile
  - `__shell_reload_if_changed` also watches `~/.private/profile`: when it changed since the shell loaded, it is re-sourced before the next prompt and logged in `~/Library/Logs/shell/reload.log`, like the files of `~/.config/shell`.
  - Checked with an old marker: the reload listed `.private/profile`.
