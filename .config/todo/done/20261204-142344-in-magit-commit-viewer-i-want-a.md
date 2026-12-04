---
type: emacs
---

in magit commit viewer I want a hotkey to open the current commit and/or pr (which the commit came from)  in github (based on knowing the repo). See my ghc ghp shell aliases for refrence

## Done

In magit commit and log buffers, on the commit at point: `SPC m o c` (`jm/magit-open-commit-in-github`) opens it on GitHub, like `ghco`, and `SPC m o p` (`jm/magit-open-pr-in-github`) opens the pull request it came from, like `ghp`, asking `gh api repos/<repo>/commits/<sha>/pulls` in the background (through a pipe: on a pty `gh` waits in its pager). The repo comes from the `origin` remote, so it works in the dotfiles too. Tested the commit URL in the running Emacs and the PR lookup in a batch Emacs.
