---
type: herdr
---

when splitting a pane, rebalance their size. we already have a mod for the rebalanacing

## Done

In `jm-pane`, `split()` (the `cmd-d`/`cmd-shift-d` keys and now the header split buttons too) opens `jm-pane-balance` right after `pane.split`, so the tab's panes get the same size. Tested in a throwaway tab: two splits right gave three equal panes.
