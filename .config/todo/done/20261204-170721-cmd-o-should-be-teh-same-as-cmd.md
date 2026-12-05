---
type: herdr
---

cmd+o should be teh same as cmd+p, but shows active (not zsh) panes

## Done

`cmd-o` stays on `jm-open-file`, since nailgun's cmd-click double-clicks a word then presses it. Without a selection (or without a focused terminal), it now opens the `cmd-p` picker (`jm-goto`) with `active`: only the panes running something else than a shell (agents, editors, ...), with their space and tab (`activeRows` in `goto.js`, tested). With a selection it still opens the file. Checked live: it listed the Claude Code panes and no zsh one.
