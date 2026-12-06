---
type: herdr
---

is there a way to change the tab color and pane colors?

## Done

Herdr has no per-tab color setting, so each tab is now tinted with its space's color (the space's mark color in the sidebar, from shared `space.colors`):

- New `jm-tabs` mod, a clone of the shipped `sheet-tabs` (`.config/herdr-app/mods/jm-tabs`): inactive tabs get a light wash of the space color (13% on light chrome, 20% on dark, stronger on hover), and the active tab, which still joins the terminal sheet, gets a 2px strip of the space color along its top. Tabs have a 2px gap so the tinted ones don't run together.
- `layouts/jm-main.json`'s `tabs` block uses `jm-tabs` instead of `sheet-tabs`.
- Pane colors stay as they are: the layout's pane `border`/`focus` colors and `programs.json` tile colors already cover those.
