---
type: shell
---

_shell_keybindings should highlight my (from my config) custom ones, also the non default ones in a different color

## Done

In a terminal, `zkeys` (`_shell_keybindings`) starts with a legend and colors each binding by where it comes from: green for the keys bound in `~/.config/shell` with a literal `bindkey '<key>' <widget>` (`__shell_config_bound_keys`), yellow for the other ones plain zsh's emacs keymap lacks (`zsh -f -c 'bindkey -e; bindkey'`: oh-my-zsh, fzf, plugins), plain for zsh's defaults. Piped, e.g. `zkeys fzf | …`, it stays plain. Checked: 6 green (⌥t, ⌥T, ⌥g, ⌃L, ⌥⌘→/←), 35 yellow.
