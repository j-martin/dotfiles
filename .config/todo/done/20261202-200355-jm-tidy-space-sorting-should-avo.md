---
type: herdr
---

- [x] jm-tidy, space sorting should avoid using the  as much as possible. For example, ~/src/github.com/j-martin/mdlive is a repo and got moved to ~
  - "Sort out spaces" (`sortPlan` in `jm-tidy/move.js`) now only puts a terminal in a repo into a space whose folder is in that repo, at its root or below. A space around it, like the `~` one, no longer counts, so `~/src/github.com/j-martin/mdlive` gets a new space at its root.
  - A folder outside any repo, e.g. `~/Downloads`, can still go to the `~` space; `~/.config` still does, its repo root being `~`.
  - Side effect: a dotfiles submodule like `~/.oh-my-zsh`, being its own repo, also gets its own space.
  - Three new `node --test` cases.
