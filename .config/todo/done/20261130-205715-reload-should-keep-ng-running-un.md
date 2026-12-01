---
type: nailgun
---

- [x] reload should keep ng running until the new binary has been compiled. A `Rebuilding...` alert should be shown.
  - The daemon died mid build: `scripts/nailgun-app` overwrote the running binary inside `Nailgun.app`, so macOS killed it (`OS_REASON_CODESIGNING`) and KeepAlive relaunched a half installed app. The app is now assembled and signed in `.build/Nailgun.app` and renamed into place, the daemon running until the `launchctl kickstart` (one restart per build, checked by tracking its PID).
  - `nailgun reload` (so also Rebuild and Restart in the menu bar) shows `Nailgun - Rebuilding…` in the daemon until it restarts, and `Rebuild failed, see Show Logs…` on failure (`rebuilding`, `rebuildFailed` actions).
