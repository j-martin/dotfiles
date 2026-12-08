---
type: nailgun, space/herdr
---

Tab should toggle. We should not have to do Shift+Tab to toggle or untoggle items like repos.

## Done

In every multiselect picker (nailgun's `Picker` and the terminal one, `PickerModel`), ⇥ now toggles the highlighted row (marks it, or unmarks it when marked) then moves down; ⇧⇥ toggles too, moving up (as in fzf). The hints say so: `⇥ marks or unmarks` in nailgun's picker, `⇥ toggle · ⇧⇥ toggle up` in the terminal.
