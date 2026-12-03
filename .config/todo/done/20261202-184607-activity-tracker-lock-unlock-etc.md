---
type: nailgun
---

- [x] activity tracker (lock, unlock, etc.) does not seem to track when I login to my account. Only shutdown. That means if I restart my computer it will only start trackign time after I lock and unlock the computer. Track login or something like that. What are my option?
  - Options were: the console login time plus fast-user-switching (chosen), the daemon start only, or the boot time (wrong when the Mac waits at the login screen).
  - When Nailgun starts in an unlocked session, `ActivityModule` logs a `login` event dated at the console login from the `utmpx` records (what `who` shows), once per login, so rebuilds and restarts do not log it again.
  - Switching users in and out logs `login` and `logout`; `nailgun activity-hours` counts `login` like `unlock` and `logout` like `lock`.
  - Checked: the current login (Nov 30 10:30) was logged once across two daemon restarts.
