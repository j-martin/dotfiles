---
type: nailgun
---

add a check to remove spaces from hc if their space's directory has been removed. Do that check for all spaces.

## Done

Already covered by `space prune` (`77dd32f5`, `8e62319e`): `SpaceOrphanRemoval` checks every space, closes the Herdr spaces made in a space folder that is gone (unless one of their terminals is busy or belongs to a live space), removes the finished `hc` terminals labeled with or working in such a folder, and unregisters their worktrees. The daemon runs `space prune` once a day (`SpacesModule.pruneInterval`), and `nailgun space prune` runs it on demand. Live, idle terminals of a gone space are left alone on purpose.
