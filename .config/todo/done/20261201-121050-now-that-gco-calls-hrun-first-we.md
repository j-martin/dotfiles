---
type: shell
---

- [x] now that gco calls hrun first, we do not need to prompt to switch space at the end
  - `gco <PR url>` (`_git_checkout_pr_from_url`, also run by nailgun's ⌘G) no longer offers "Switch to Herdr space" or
    "Open worktree in a new Herdr space" when the branch is in another worktree: "Switch to worktree" is enough, since
    `hrun` (or the ⌘G tab) already opens the checkout in Herdr. `_git_checkout_branch_or_worktree` takes `false` as a
    second argument to hide that entry; plain `gco <branch>` still offers it.
