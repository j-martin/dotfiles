---
type: shell
---

- [x] alias to list which <cmd> | fzf -> cd to the dir. Use realpath.
  - `cdw <cmd>` (`_which_cd` in `functions/shell`): lists `which -a <cmd>`, resolves each with `realpath`, dedupes
    their directories, picks one with fzf (straight there when only one) and `cd`s to it, e.g. `cdw node` lands in the
    real install directory rather than the mise shims.
