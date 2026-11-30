---
type: shell
---

- [x] Go through all aliases: for every `git` alias starting with `g`, create the equivalent `h` one dynamically when the shell starts, and remove the old `h…` aliases the dynamic ones overwrite, e.g. `gms` => `hms`.
  - `_home_aliases_from_git`, run by `aliases/home`, defines `h<name>` for each `g<name>` alias (oh-my-zsh's included) as `__home_run g<name>`, which runs that alias's command with the arguments in a subshell where `GIT_DIR` and `GIT_WORK_TREE` target the dotfiles, so every git call inside, functions included, does. Names taken by a command or function, e.g. herdr's `hc`, are skipped. Removed the hand-written `hd`, `hdf`, `hll` and `hms`.
