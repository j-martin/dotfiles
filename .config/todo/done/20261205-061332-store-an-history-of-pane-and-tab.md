---
type: herdr
---

store a history of panes and tabs and spaces so I can jump back in time. With a hotkey, show a list based on recency.
store with it information like, the command executed so we can search that as well

## Done

- `herdr-app/mods/jm-pane/history.js` (tested in `history.test.js`): a per-pane history (when it was last focused, its shell's last 20 commands, the 200 most recent panes) kept in `shared("jm-pane.history")`, so it survives a window restart. Every `jm-pane` header records the commands its shell runs (from the `jm.last-command` label it already polls), and the focused pane's header records when it got the focus, so recency is kept while the picker is closed. Mods can't import across mod folders (nor through a symlink), so `jm-pane` owns it and `jm-goto` only reads the key.
- `jm-goto` (cmd-p): a `Recent` group (Tab cycles to it) listing every live pane alone, the last focused first, with how long ago, its space › tab and folder; it starts on the previous pane, like alt-tab. A pane's past commands match the filter in every group. Closed panes aren't listed.
- `cmd-e` (`mod.open:jm-goto-recent`, a launcher mod since `mod.open` takes no props) opens `jm-goto` on `Recent`.
