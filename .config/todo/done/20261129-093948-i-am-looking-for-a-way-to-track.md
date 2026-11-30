---
type: herdr
---

- [x] I am looking for a way to track the history of the notifications (needs you). Does Herdr do that by default? Can we write those to a file?
  - Herdr keeps none: its notifications are transient toasts. nailgun's `HerdrNotificationsModule` follows `hc events --json` and appends each agent turning `blocked` (needs you) or `done` to `~/.local/share/nailgun/herdr-notifications.jsonl` (date, status, terminal, title, folder; trimmed to 1,000 lines at start once over 2,000). The `herdr.notifications` action lists them latest first, Enter focusing the agent.
