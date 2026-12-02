---
type: system
---

- [x] replace monitorcontorl/better dysplay with stillcolor
  - `brew-cask:stillcolor` replaces `brew-cask:betterdisplay` in `bootstrap.toml` (MonitorControl was not listed), installed with `mise bootstrap packages apply` and started. BetterDisplay and MonitorControl are left installed, to remove by hand; Stillcolor's own menu enables its launch at login.
