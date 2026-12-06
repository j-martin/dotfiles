---
type: herdr
---

take /Users/jm/.config/herdr-app/layouts/main.json and backport the changes from /Users/jm/.config/herdr-app/layouts/jm-main.json (see git log). Ask which changes to backport. At the end /Users/jm/.config/herdr-app/layouts/jm-main.json should be updated.

## Done

`jm-main.json` is now the 0.1.20 `main` (the `sheet-side` / `sheet-tabs` / `sheet-pane` sheet, with its Pane gaps, Sidebar button, Space marks and Helpers options), `cloned_from` updated, with the changes picked backported:

- `jm-spaces` for the spaces list (the ⌃N numbers), in place of `sheet-side`'s spaces part.
- `jm-files` and `jm-changes` for the panel, Changes first. They don't know the new `bare` prop yet, so they keep their own frame inside the sheet; the prop is passed for when they do.
- The `jm-open-file` link handler.
- The paper/graphite theme the theme picker had written into the layout, kept so the look stays the same.

Not backported, as asked: the sizes (sidebar, spaces/agents split, panel width), the `jm-pane` header (`sheet-pane` now) and the old card frames. Herdr loads it without errors.
