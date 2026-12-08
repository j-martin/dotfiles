---
type: shell
---

_rg_less When being run outside of a regular repository, we'll use the .gitignore from the ometer and therefore find nothing.

## Done

`_rg_less` (`uu`, and `_rg_cased`/`uc` through it) adds `--no-ignore-vcs` when git ignores the current folder itself (`__rg_ignore_flags`, `git check-ignore`): a folder under `~` that no repo but the dotfiles holds, whose `~/.gitignore` ignores everything, so `rg` found nothing. In a real repo or a tracked dotfiles folder (`~/.nailgun`, `~/.config`) the ignores still apply.
