---
type: nailgun, space
---

move herdr command to space if it even makes sense to keep.

## Done

Removed `nailgun herdr focus` (as answered): nothing called it, and `herdr-app status` with `herdr-app ls` give the same. The Herdr module's focus polling, its only user of that code, now reads the focused pane from `HerdrClient.status()` and `layout()` directly.
