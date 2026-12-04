---
type: shell
---

hrun should try to find the nearest repo as the space. Or else, ~ will always win

## Done

`_herdr_space_containing` (used by `hrun`) only takes a parent space within the folder's git repo, so the `~` space no longer takes every repo under `~/src`: a repo without its own space gets a new one. Outside a repo, and in the dotfiles (whose repo is `~`), it is unchanged. Checked against the open spaces: `~/src/github.com/pulumi/actions` now matches no space (was `~`), `~/.config/shell` still matches `~`.
