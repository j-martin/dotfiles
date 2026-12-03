---
type: shell
---

- [x] add an alias to run a mise command with _mise_unlocked
  - `mu <args>` runs `mise <args>` with `_mise_unlocked` (`locked = true` disabled, locked again after, even on failure or Ctrl-C), e.g. `mu install`, next to `mup`/`mupg`. Tested with `mu --version`: the configs are locked again after.
