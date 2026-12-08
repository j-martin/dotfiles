---
type: nailgun, space/herdr
---

`n s rm` should delete the space in herdr and all its tabs

## Done

`space rm` (`SpaceRemoval.remove`, so also `rm --done` and `prune --archive`) finds the space's Herdr space before ending its terminals and closes it with its tabs (`space.close` on `herdr-app.sock`, through the new `SpaceTerminals.closeHerdrSpace`) once the space is archived, without asking; nothing happens without the Herdr app. The menu bar's own `closeInHerdr` after `rm` is gone, the CLI does it.
