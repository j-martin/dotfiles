---
type: git
---

- [x] `hsync` should reset the home status async check.
  - `hsync` is now `_home_sync`, replacing the generated alias: it runs `git sync` on the dotfiles, deletes the cached out of sync warning, and runs `_home_sync_check` again in the background, keeping the sync's exit status.
