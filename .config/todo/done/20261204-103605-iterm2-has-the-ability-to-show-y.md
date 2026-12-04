---
type: herdr
---

iterm2 has the ability to show you the process tree/parents of the current app. Can we have that when we click on the process name?

## Done

A click on the program name of a pane header (`jm-pane`) opens the new `jm-process-tree` dialog: the terminal's shell, then what runs under it, indented, with each process's PID, CPU %, memory and age, and the full command on hover. It refreshes every 2s and Esc closes it. `mod.open jm-process-tree` shows the focused pane's tree, for a key binding. The parsing and tree are in `tree.js`, tested by `node --test mods/jm-process-tree/tree.test.js`. Checked in the window: a zsh running `git log`, under it `less`.
