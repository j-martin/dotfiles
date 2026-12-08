---
type: nailgun, space/herdr
---

hrun should handle gracefully branching errors


$ hrun
Space name [devtools]: morning-login
Created ~/src/spaces/20261208-morning-login
Fetching nestoca/devtools…
Adding devtools-feat-morning-login…
Updating 20261208-morning-login…
Could not add every repo:
nestoca/devtools: git -C /Users/jm/src/github.com/nestoca/devtools worktree add --quiet -b feat/morning-login /Users/jm/src/spaces/20261208-morning-login/devtools-feat-morning-login origin/HEAD failed (255): fatal: cannot lock ref 'refs/heads/feat/morning-login': 'refs/heads/feat/morning-login/allow-to-disable-Warp-reconnect' exists; cannot create 'refs/heads/feat/morning-login'

## Done

Before `git worktree add`, `SpaceActions.add` (so `space add`, `create`, `run`/`hrun`) checks the branch against the repo's local branches (`SpaceGit.refConflict`: a branch it is a folder of or that is a folder of it, git's `cannot lock ref`, or a case clash). On a conflict it asks through `Prompter`: a free name (`SpaceGit.freeRefName`: `feat/morning-login-2` next to `feat/morning-login/allow-…`, `fix/a-b` under `fix/a`), the existing branch when it is not checked out, another name typed, or skipping the repo. An exact existing branch is still reused. A worktree that still fails says which folder and branch: `<org/repo>: could not add <folder> on <branch>: <git error>`.
