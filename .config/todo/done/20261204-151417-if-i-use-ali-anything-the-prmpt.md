---
type: shell
---

if I use `ali anything` the prmpt line gets messed up. The issue is not the the `ali` alias.

## Done

`ali` re-sources `~/.config/shell/base`, which ran `_herdr_prompt` again: it split the already split prompt and added its hooks twice. `_herdr_prompt` now does nothing once set up in the shell. Tested in a Herdr terminal: after `ali zzzz`, the folder line and `$` are right. Re-sourcing still prints `[warn] ... is already an alias` lines.
