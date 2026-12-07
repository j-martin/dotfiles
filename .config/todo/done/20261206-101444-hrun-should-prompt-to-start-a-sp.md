---
type: shell
---

hrun, should prompt to start a space from a repo, then list the local repos

## Done

`hrun` (`space run`) without arguments starts its space picker with "Start a space from a repo": it lists the local clones (`LocalRepos`), asks the space's name (the repo's by default), creates the space with a worktree of the repo, then goes on as before (its root or the repo, then claude, copilot or zsh, in a new tab of its Herdr space). With a query matching no space, e.g. `hrun infra`, the row is offered too, and the clones matching the query are listed. `~/AGENTS.md` and `space help` say so. Checked in a scratch Herdr terminal: the row comes first and lists the clones (cancelled there).
