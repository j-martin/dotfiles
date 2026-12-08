---
type: nailgun, space/herdr
---

n s create, After it has been created, we need to open that space in Herdr and cd in the directory/repo

## Done

`space create` (all its paths: name or ticket, PR URL, from a checkout), run in a Herdr terminal (`$HC_TERMINAL_ID`), now shows its Herdr space itself, opened with a shell in its start folder, a failure only reported; `--no-show` skips it. A space's start folder (`Space.start`, used by `space show`, `msc`'s `cd` and `space arrange`) is now its only repo for a dated space with one repo, the PR worktree for a review space, else its root, so `msc` lands in the repo. Callers from nailgun's UI (no `$HC_TERMINAL_ID`) keep showing it themselves.
