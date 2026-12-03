---
type: shell
---

- [x] _herdr_machine_toggle should automatically remove unreachable machines
  - `hdm` (`_herdr_machine_toggle`) first removes the machines `hc machine ls` reports `unreachable`, saving them like a toggle (`__herdr_machine_forget_unreachable`), so they show as `forgotten` and can be added back. An unreachable machine named on the command line is only removed, not added back right after.
