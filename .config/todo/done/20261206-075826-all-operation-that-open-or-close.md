---
type: herdr
---

all operations that open or close panes should rebalance their size.

## Done

`jm-pane-balance` has an `auto` mode: `jm-main` keeps it alive as an invisible floating block (`auto-balance`), which re-renders whenever the panes change and, 400 ms after a tab gains or loses a pane (once Herdr has written the new split), balances that tab as ⌥⌘= does. It applies to every way a pane opens or closes (splits, closes, programs exiting), in every tab, the shown one or not; a tab left with one pane, and new tabs, are left alone. `changedTabs` in `balance.js` is tested. Tried in a scratch tab: two splits give three equal thirds, closing one gives two halves.
