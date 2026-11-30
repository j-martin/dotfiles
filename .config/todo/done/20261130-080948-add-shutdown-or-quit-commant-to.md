---
type: nailgun
---

- [x] add shutdown or quit commant to quit nailgun
  - `nailgun quit` unloads the `dev.nailgun` LaunchAgent (`launchctl bootout`; its `KeepAlive` would restart a daemon that only exited), so it stays stopped until `nailgun start` or the next login. Also Quit Nailgun (⌘Q) in the menu bar menu and the `quit` action.
