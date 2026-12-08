---
type: nailgun, space/herdr
---

In herdr,space Sidebar,  Add the option to delete the space using `nspace rm`.

## Done

The space menu of the sidebar (`jm-spaces`' right-click, `jm-menu`) already had "Remove space" running `msr` (`space rm`, then `space close`) in a new tab of the space, but only when the Herdr space's folder was exactly the space's root, so it was missing for a Herdr space opened in a repo of the space (a review space's PR worktree, and now a space with one repo). `jm-menu` now takes the one space holding the folder (`space which`), and the item reads "Delete space (space rm)".
