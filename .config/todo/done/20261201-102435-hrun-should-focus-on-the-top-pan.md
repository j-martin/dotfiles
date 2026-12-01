---
type: shell
---

- [x] hrun, should focus on the top pane if there are more than one
  - Herdr focuses the new pane on a split, so after splitting the `$SHELL` pane below the command,
    `__herdr_split_shell_below` focuses the top pane back with `pane.focus`. Checked live: `focused_pane` is the top one.
