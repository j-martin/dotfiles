---
type: shell
---

- [x] atmp, $AGENT is set, so it should not prompt as to which to pick
  - `atmp` (and so ⌘N in the clipboard picker) uses `$AGENT` (`local`, `claude` or `copilot`) when set, like `hrun`, and only asks Local, Claude or Copilot when it is not.
