---
type: nailgun, clipboard
---

- [x] allow to run the equivalent of gco on PR urls
  - In the clipboard picker, ⌘G on a pull request (or a PR comment) opens a new Herdr tab, in the space holding its
    clone, else a new space, that runs `gco <PR url>`: it clones under `~/src` when missing, checks out the branch (or
    prompts about its worktree) and leaves a zsh in the checkout. The hint line shows `⌘G checks out in Herdr`.
  - `gco` sees `__GIT_CHECKOUT_HERE` from that tab and checks out in place instead of opening another tab with `hrun`.
