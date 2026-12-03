---
type: shell
---

- [x] move all binding in a ~/.config/shell/keybindings file
  - New `~/.config/shell/keybindings` (zsh interactive only), sourced by `base` after the functions and aliases: `bindkey -e` and `KEYTIMEOUT` and the ⌥⌘←/→ word moves from `.zshrc`, and the `zle -N`/`bindkey` of ⌥T (`functions/shell`), ⌥G (`functions/git`) and Herdr's ^L (`functions/herdr`), whose widget functions stay there. The live reload watches it (tested).
