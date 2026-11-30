---
type: nailgun
---

- [x] Run `nailgun reload` when `h sync` changes nailgun's files or config.
  - `hsync` (`_home_sync`) compares `HEAD` before and after the sync: pulled `~/.nailgun` changes start `nailgun reload` in the background (logged to `~/Library/Logs/nailgun/reload.log`), pulled `~/.config/nailgun` changes only send `nailgun send reload`, the daemon also reloading its config by itself.
