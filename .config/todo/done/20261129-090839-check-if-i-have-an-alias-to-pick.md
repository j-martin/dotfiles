---
type: shell
---

- [x] Check if I have an alias to pick a file with fzf and give me its absolute path.
  - There was none: `_fzf`, `_fzf_pick`, `_fzf_with_preview` and `_with_fzf` give the relative path. Added `fza [query]` (`_fzf_absolute_path`): picks a file with the preview picker and prints its absolute path.
