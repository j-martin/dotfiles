---
type: nailgun, space/herdr
---

n s sync should rename the space in herdr

## Done

`space sync` renames the space's Herdr space after it (`displayName`: its `name`, else its folder without the date) when its name differs, after the rename it may offer; `space sync --all` (nailgun's 30-minute sync) does it for every space, and so does `space arrange`. `SpaceArrange.renames` finds them (the Herdr space standing for each space, as `space show` finds it), `SpaceArrange.followNames` applies them; a Herdr failure is only reported.
