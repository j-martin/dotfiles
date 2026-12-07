---
type: nailgun, space
---

ng space, the .idea should contain the current space, not all spaces

## Done

The generated `.idea` only held the current space, but a symlinked repo pointing at a folder holding the spaces (e.g. `jm -> ~` in a space) made the IDE index every space through it. `SpaceIDEProject` now excludes the spaces folder seen through such a symlinked repo (e.g. `jm/src/spaces`) in `space.iml`, next to `contexts`. Run `space sync` in a space to regenerate its project.
