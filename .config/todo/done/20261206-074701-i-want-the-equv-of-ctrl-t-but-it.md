---
type: shell
---

i want the equivalent of ctrl+t, but it returns an absolute path

## Done

⌥⇧T (`__fzf_absolute_files_widget` in `functions/shell`, bound in `keybindings`) picks files like ⌃T, from `$FZF_CTRL_T_COMMAND` else `$FZF_DEFAULT_COMMAND`, several with tab, and inserts them as absolute paths. It replaces zsh's default ⌥⇧T, `transpose-words`.
