---
type: shell
---

- [x] gco for url shoud usr hrun
  - In Herdr, `gco <PR url>` (`_git_checkout_pr_from_url`) still clones when missing, fetches and checks out the PR
    branch, then opens the checkout with `hrun` (a new tab of its Herdr space, else a new space) and leaves the current
    shell where it was. Nothing is opened when the branch was not checked out there (cancelled, or a worktree's space
    picked). Outside Herdr it `cd`s as before.
