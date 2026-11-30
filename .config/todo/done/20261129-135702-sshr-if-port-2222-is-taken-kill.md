---
type: shell
---

- [x] sshr, if port 2222 is taken, kill the process lokcing it on the remote.
  - `__ssh_reverse_free_port` lists then kills what listens on the port on the host (`lsof`), and stops if it is still taken.
