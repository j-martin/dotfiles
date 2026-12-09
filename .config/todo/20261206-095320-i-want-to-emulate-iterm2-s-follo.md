---
type: herdr+nailgun
synchronous: true
---

I want to emulate iterm2's follow cursor to select the pane when moving the cursor. I think herdr-app (cli) or the api may be able to give enough information about the layout for nailgun to infer the pane vs cursor position when herdr is focus. I want to test that as prototype.

## Findings (2026-12-08)

Herdr does not expose where its panes are on screen, so nailgun cannot map the pointer to a pane yet:
- `hc` (core JSON-RPC): terminals with `cols`/`rows` only; `Display.cell` gives the cell size in pixels.
- `herdr-app ls`/`status`: spaces, tabs, panes and the focused pane, no bounds or split tree. `pane.focus {pane}` exists to focus one.
- `view.json`: per tab the focused pane and the pane order (`before`), no splits or ratios.
- Accessibility: the window is a single `AXGroup` (GPUI), no pane elements.
- Mod kit: `panes()` has no bounds; `on_hover`/`on_window_mouse_move` only see a mod's own elements, not terminal panes.

Options: ask Herdr for pane bounds (e.g. in `herdr-app ls`, or a `pane.at {x, y}` command, or a native focus-follows-mouse setting), or a fragile prototype rebuilding the split tree from each pane's `cols`/`rows` × cell size and the window frame.

Decision: draft Herdr feedback (`herdr-app feedback`, to review and send) asking for focus-follows-mouse or pane bounds/`pane.at`; keep this todo open until Herdr ships it.

## Prototype (2026-12-08)

Built anyway, guessing the panes: `HerdrPaneGeometry` rebuilds the shown tab's split from each pane's `cols`/`rows` (panes side by side share their rows, stacked ones their columns, `herdr-app ls` order), sized by the cell size and anchored at the window's bottom right. `HerdrFollowMouse` focuses the pane under the pointer after `herdr.followMouse.delaySeconds` with no button down, while Herdr is frontmost. `nailgun action herdr.showPaneGeometry` outlines the guess (green: focused). Calibrated `cellHeight: 17.25` (Herdr's rows are taller than Fira Code's ascent + descent). Checked on two stacked panes; side-by-side and 3+ pane tabs are untested. Left open until tried for a while.
