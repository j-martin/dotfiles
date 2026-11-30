---
type: git
---

- [x] Move `_ssh_allow_password` and its rollback out of `.setup/setup.sh` and into `.config/shell`.
  - They are in the new `~/.config/shell/functions/ssh`, with `_ssh_keys_only` (the rollback, still run by `setup.sh`, which sources the file), `_ssh_status` and `sshr`'s functions; `_ssh_allow_password` no longer needs bash's `BASHPID`, so it runs in zsh.
