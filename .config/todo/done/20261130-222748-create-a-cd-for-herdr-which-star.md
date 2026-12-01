---
type: shell
---

- [x] create a "cd" for herdr which starts a new pane in either a new space or an existing one if there is the same space or parent (dir) already existing
  - Added `cdh [folder]` (`_herdr_cd` in `shell/functions/herdr`, the current folder by default): opens a shell on the folder in a new tab of the Herdr space opened on it or on its closest parent (`_herdr_space_containing`, the deepest match), else in a new space. `hcd` was taken by the `home` aliases (`gcd` in the dotfiles). Like `__agent_herdr_new_tab`, it opens a tab, the pane of a new tab; say if a split of the current tab of that space is wanted instead.
