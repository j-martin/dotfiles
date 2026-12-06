---
type: herdr
---

move the rebalance logic in jm-tidy

## Done

The pane balancing lives in `jm-tidy` now: `balance.js` and its tests moved there, `rebalance.js` edits the split tree, and `jm-tidy` gained a "Balance panes" row (tabs with several panes), props `{ balance: true }` (balance the focused tab and close) and `{ auto: true }` (the always-on rebalance, the invisible `auto-balance` floating block of `jm-main`). `mod.open` cannot pass props, so ⌥⌘= and `jm-pane`'s split button open `jm-tidy-balance`, a 1×1 shim opening `jm-tidy` with `{ balance: true }`. `jm-pane-balance` is gone. Tried: splitting a scratch tab twice still gives three equal panes.
