---
type: herdr
---

- [x] herdr, `jm-move` is broken when a remote machine is unreachable. It should just ignore those.
  - Sorting spaces (`jm-move-tab`) now leaves out the spaces and panes of the machines `hc machine ls` reports unreachable (`unreachableMachines`), instead of waiting for their `git` to time out, and a repo root that cannot be read falls back to the folder.
