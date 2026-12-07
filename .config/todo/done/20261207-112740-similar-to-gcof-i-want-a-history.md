---
type: shell
---

Similar to `gcof`, I want a history of the branches I have checked out. The latest checked out branches should appear at the bottom. I would like to be able to have a function that generates that and also another one that allows me to copy it to my clipboard.

## Done

`_git_branch_history [N]` (`gbh`, `~/.config/shell/functions/git`) prints the local branches checked out in the current worktree, from its reflog, each once at its last checkout, the latest at the bottom (last 20 by default; detached checkouts and deleted branches skipped). `_git_copy_branch_history [N]` (`gbhc`) copies it to the clipboard.
