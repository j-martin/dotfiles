---
type: nailgun, space/herdr
---

make sure the space AGENTS.md tells the agent to create worktrees using the `n space` commands when asked to do some extra work in a repo that is not already in the space.

## Done

The generated space `AGENTS.md` (`SpaceAgentsFile.repoLines`), with or without repos, tells the agent to add a repo not in the space before working in it: `minigun space add --space <folder> --repo <org/repo> --folders` (a worktree on a new branch, its folder printed; `--symlink` to read the main checkout), never cloning it, working in its main checkout or `git worktree add`ing it elsewhere. Existing spaces get it on their next sync (`sync --all`, every 30 minutes, once the app is rebuilt).
