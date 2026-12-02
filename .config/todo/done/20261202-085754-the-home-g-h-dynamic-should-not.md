---
type: shell
---

- [x] the home g => h dynamic should not override pre-configured aliases. Show a warning (which can be disabled with an env var) when that happens
  - `_home_aliases_from_git` leaves an existing `h<name>` alias alone, e.g. agents' `ha` that `ga` replaced, and warns `` `ha` is already an alias, not replaced by the dotfiles one of `ga` `` unless `HOME_ALIASES_NO_WARN` is set. Its own aliases are still redefined when re-sourced.
