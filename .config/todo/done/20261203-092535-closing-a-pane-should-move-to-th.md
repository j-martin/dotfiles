---
type: herdr
---

closing a pane should move to the pane above the closed one, not the top one

## Done

- ⌘W (`jm-close-pane`) and ⇧⌘W (`jm-close-pane-now`) close the pane then focus the pane above it (`close.js`): the one before it in its tab (`above.js`, `paneAbove`; panes have no position, so the previous one, above in a stacked tab), the next one for the top pane. Mods can't import each other, so ⇧⌘W now opens `jm-close-pane` with `{ now: true }`, which closes without asking. Unit tested and `herdr-app check` passes for both; not tried in the app.
