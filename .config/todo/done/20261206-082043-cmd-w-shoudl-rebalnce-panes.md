---
type: herdr
---

cmd+w should rebalance panes

## Done

⌘W closes with the same `pane.close` the `jm-tidy` watcher rebalances after, so the miss was a race: the watcher balanced at once, sometimes before Herdr had written the new layout (two quick splits gave `[25,25,50]` half the time). It now balances at once, then again 300 ms later, a no-op when the first pass was right (`SETTLE_MS` in `jm-tidy/main.js`). Six splits-then-⌘W runs in a scratch tab all gave thirds then halves.
