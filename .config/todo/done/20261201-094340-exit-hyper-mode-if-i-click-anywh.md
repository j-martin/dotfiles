---
type: nailgun, hotkeys
---

- [x] exit hyper mode if I click anywhere
  - A left or right click anywhere now leaves the active mode (Hyper), like Escape or Q: `KeyMonitor`'s event tap,
    which already watched clicks, calls `Automation.exitMode` on mouse down. Noted in the `hotkeys.yaml` header.
