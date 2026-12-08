---
type: shell
---

gcof should also have the option to detach the other worktree so we can check out the branch we want.

## Done

`gcof` (`_git_checkout_branch_or_worktree`, also used when checking a PR out from its URL), when the branch is checked out in another worktree, now offers `Detach worktree '<path>' and checkout here` next to switching to it and removing it: `__git_detach_worktree` runs `git -C <worktree> switch --detach`, refusing when the worktree has uncommitted changes, and asking first when it is a main checkout a space links (a symlinked repo), then checks the branch out here.
