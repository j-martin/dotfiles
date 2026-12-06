---
type: shell
---

zsh, i want a way to show all keybindings like ctrl+t, alt-t, etc.

## Done

`zkeys` (`_shell_keybindings` in `functions/shell`) lists the zsh key bindings with ⌃ and ⌥ spelled out, leaving out the keys that only type themselves; `zkeys <query>` keeps the matching ones, e.g. `zkeys fzf`.
