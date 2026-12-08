---
type: nailgun, space/herdr
---

When switching to a space with gcof, cd in the correct repo/worktree as well. Right now we're sitting in the space root, which is kind of pointless.

## Done

`gcof`'s "Show the space in Herdr" entry (when the branch is checked out in a space's worktree) now runs `space show <space> <worktree> --focus` instead of passing the space root. `space show` takes a main checkout the space links through its link (`SpaceStore.which`), and with the new `--focus`: when the space's Herdr space is open, it focuses its terminal already in that worktree (a shell before an agent), else opens a new tab with a shell there; when not open, the new Herdr space starts in the worktree. The entry now names the worktree.
