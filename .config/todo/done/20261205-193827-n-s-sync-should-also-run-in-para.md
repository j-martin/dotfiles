---
type: nailgun
---

n s sync should also run in parallel. all that stuff should be parallelised.

## Done

`space sync --all` syncs 4 spaces at once, and each space sends up to 8 requests at once (PRs refreshed, the PRs of
its branches, its tickets and their links), its review refresh alongside. Also parallel now: the PR searches and
related PR states of a review space, the worktrees of `create`/`add` (one thread per repo), the terminals ended by
`msr` and followed by `msm`/`mss`/`msn`, `rename --all`, the machines' scheduled sync, and the labels of finished
terminals read by `space prune`. `sync --all` on 2 spaces went from 2.6 s to 1.9 s.
