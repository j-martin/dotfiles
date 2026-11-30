---
type: herdr
---

- [x] if I click on the cwd in the pane top bar, copy it in the clipboard like the branch name
  - `jm-pane` (the `jm-main` layout's pane header) now draws the folder as a clickable label: a click copies the full path (not the `~` form), shows "Copied" for a moment, and the tooltip says so. The branch pill and the folder share one `copyFor` helper, so each says "Copied" on its own. The shipped `pane` mod (other layouts) is unchanged. `Herdr check` passes.
